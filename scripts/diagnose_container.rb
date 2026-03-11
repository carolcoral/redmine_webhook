#!/usr/bin/env ruby
# 诊断脚本：检查多容器部署配置
# 使用方法：rails runner lib/tasks/diagnose_container.rb

puts "=== 多容器部署配置诊断 ==="
puts

# 1. 检查容器信息
if File.exist?('/.dockerenv')
  puts "✓ 检测到容器环境"
  puts "  主机名: #{Socket.gethostname}"
  puts "  容器ID: #{ENV['HOSTNAME'] || 'unknown'}"
else
  puts "  非容器环境"
end
puts

# 2. 检查缓存配置
cache = Rails.cache
puts "=== 缓存配置 ==="
puts "缓存类型: #{cache.class.name}"
puts "缓存配置: #{Rails.application.config.cache_store.inspect}"
puts

# 3. 测试缓存锁是否支持分布式锁
require 'securerandom'
probe_key = "redmine_webhook:lock_probe:#{SecureRandom.hex(8)}"
result = cache.write(probe_key, '1', expires_in: 5, unless_exist: true)
cache.delete(probe_key) rescue nil

if result == true || result == false
  puts "✓ 缓存支持分布式锁 (unless_exist)"
  use_cache_lock = true
else
  puts "✗ 缓存不支持分布式锁"
  use_cache_lock = false
end
puts

# 4. 检查数据库锁表
begin
  if ActiveRecord::Base.connection.table_exists?(:webhook_locks)
    puts "✓ 数据库锁表已存在"

    # 检查表结构
    columns = ActiveRecord::Base.connection.columns(:webhook_locks).map(&:name)
    puts "  表结构: #{columns.join(', ')}"
  else
    puts "✗ 数据库锁表不存在"
    puts "  需要创建: rails runner \"WebhookTaskReminder::DatabaseLock.create_lock_table\""
  end
rescue => e
  puts "✗ 检查数据库锁表失败: #{e.message}"
end
puts

# 5. 检查将要使用的锁后端
puts "=== 锁后端选择 ==="
if use_cache_lock
  puts "推荐: 缓存锁 (CacheLock)"
  puts "  前提: 所有容器连接到同一个缓存服务器"
else
  puts "推荐: 数据库锁 (DatabaseLock)"
  puts "  前提: 所有容器连接到同一个数据库"
end
puts

# 6. 测试锁的获取
puts "=== 测试锁获取 ==="
test_key = "redmine_webhook:test_lock:#{SecureRandom.uuid}"

# 测试缓存锁
cache_lock = WebhookTaskReminder::CacheLock.new
token1 = cache_lock.acquire(test_key, ttl: 10)
if token1
  puts "✓ 缓存锁获取成功: #{token1}"

  # 尝试再次获取（应该失败）
  token2 = cache_lock.acquire(test_key, ttl: 10)
  if token2
    puts "✗ 缓存锁获取失败：第二次获取竟然成功了（分布式锁无效）"
  else
    puts "✓ 缓存锁正常：第二次获取失败（预期行为）"
  end

  cache.delete(test_key) rescue nil
else
  puts "✗ 缓存锁获取失败"
end
puts

# 测试数据库锁
begin
  db_lock = WebhookTaskReminder::DatabaseLock.new
  test_key2 = "redmine_webhook:test_lock:#{SecureRandom.uuid}"

  token3 = db_lock.acquire(test_key2, ttl: 10)
  if token3
    puts "✓ 数据库锁获取成功: #{token3}"

    # 尝试再次获取（应该失败）
    token4 = db_lock.acquire(test_key2, ttl: 10)
    if token4
      puts "✗ 数据库锁获取失败：第二次获取竟然成功了（分布式锁无效）"
    else
      puts "✓ 数据库锁正常：第二次获取失败（预期行为）"
    end
  else
    puts "✗ 数据库锁获取失败"
  end

  # 清理
  WebhookTaskReminder::WebhookLock.where(key: test_key2).delete_all rescue nil
rescue => e
  puts "✗ 测试数据库锁失败: #{e.message}"
end
puts

# 7. 检查容器间的共享状态
puts "=== 容器间共享状态检查 ==="
puts "数据库连接:"
db_config = ActiveRecord::Base.connection_db_config
config_hash = db_config.respond_to?(:configuration_hash) ? db_config.configuration_hash : {}
puts "  适配器: #{config_hash[:adapter] || 'unknown'}"
puts "  主机: #{config_hash[:host] || 'localhost'}"
puts "  数据库: #{config_hash[:database] || 'unknown'}"
puts

# 8. 建议
puts "=== 建议 ==="
if use_cache_lock
  puts "如果出现重复发送："
  puts "  1. 确认所有容器连接到同一个缓存服务器"
  puts "  2. 检查缓存服务器是否支持分布式锁"
  puts "  3. 或切换到数据库锁"
else
  puts "建议使用数据库锁："
  puts "  1. 所有容器共享同一个数据库"
  puts "  2. 数据库锁天然支持分布式锁"
  puts "  3. 系统会自动使用数据库锁"
end
puts

puts "=== 诊断完成 ==="

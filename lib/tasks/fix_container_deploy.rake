namespace :webhook do
  desc '快速修复多容器部署重复发送问题'
  task fix_container_deploy: :environment do
    puts '=== 修复多容器部署重复发送问题 ==='
    puts

    # 1. 创建数据库锁表
    puts '步骤1: 创建数据库锁表...'
    begin
      WebhookTaskReminder::DatabaseLock.create_lock_table
      puts '✓ 数据库锁表创建成功'
    rescue => e
      puts "✗ 数据库锁表创建失败: #{e.message}"
      puts "可能表已存在，继续下一步..."
    end
    puts

    # 2. 检查表是否创建成功
    if ActiveRecord::Base.connection.table_exists?(:webhook_locks)
      count = WebhookTaskReminder::WebhookLock.count
      puts "✓ 锁表已存在 (#{count} 条记录)"
    else
      puts '✗ 锁表不存在，修复失败'
      exit
    end
    puts

    # 3. 清理过期锁
    puts '步骤2: 清理过期锁...'
    deleted = WebhookTaskReminder::DatabaseLock.cleanup_expired_locks
    puts "✓ 已清理 #{deleted} 个过期锁"
    puts

    # 4. 测试锁机制
    puts '步骤3: 测试锁机制...'
    lock = WebhookTaskReminder::DatabaseLock.new
    test_key = "test_lock_#{SecureRandom.hex(8)}"
    
    token1 = lock.acquire(test_key, ttl: 10)
    if token1
      puts "✓ 第一次获取锁成功: #{token1}"
      
      token2 = lock.acquire(test_key, ttl: 10)
      if token2
        puts '✗ 第二次获取锁成功（不应该成功）'
        puts '警告：锁机制可能不正常'
      else
        puts '✓ 第二次获取锁失败（正确行为）'
        puts '✓ 锁机制正常'
      end
      
      lock.release(test_key, token1)
    else
      puts '✗ 第一次获取锁失败'
      puts '警告：锁机制可能不正常'
    end
    
    # 清理测试锁
    WebhookTaskReminder::WebhookLock.where(key: test_key).delete_all
    puts

    # 5. 显示配置建议
    puts '=== 配置建议 ==='
    puts
    puts '请在容器配置中添加以下环境变量：'
    puts
    puts '方法1：在 docker-compose.yml 中添加'
    puts '```yaml'
    puts 'services:'
    puts '  redmine:'
    puts '    environment:'
    puts '      - WEBHOOK_FORCE_DB_LOCK=true'
    puts '```'
    puts
    puts '方法2：在容器启动命令中添加'
    puts '```bash'
    puts 'export WEBHOOK_FORCE_DB_LOCK=true'
    puts '```'
    puts
    puts '方法3：在环境变量文件中添加（.env）'
    puts '```'
    puts 'WEBHOOK_FORCE_DB_LOCK=true'
    puts '```'
    puts

    puts '然后重启所有容器：'
    puts '```bash'
    puts 'docker-compose restart'
    puts '```'
    puts

    puts '验证修复：'
    puts '```bash'
    puts 'docker-compose logs | grep "Lock backend:"'
    puts '```'
    puts
    puts '期望看到：'
    puts '[WebhookTaskReminder] Force using database lock (WEBHOOK_FORCE_DB_LOCK=true)'
    puts '[WebhookTaskReminder] Lock backend: WebhookTaskReminder::DatabaseLock'
    puts

    puts '=== 修复完成 ==='
    puts
    puts '注意：'
    puts '1. 设置环境变量后必须重启所有容器'
    puts '2. 确保所有容器都连接到同一个数据库'
    puts '3. 建议定期清理过期锁（每天一次）'
    puts '   rake webhook:cleanup_expired_locks RAILS_ENV=production'
  end
end

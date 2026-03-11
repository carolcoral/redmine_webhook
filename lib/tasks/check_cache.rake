namespace :webhook do
  desc '检查缓存配置和锁机制'
  task check_cache: :environment do
    puts '=== 缓存配置检查 ==='
    puts

    # 1. 检查缓存存储类型
    cache_store = Rails.cache
    puts "缓存存储类型: #{cache_store.class.name}"
    puts "缓存配置: #{Rails.application.config.cache_store.inspect}"
    puts

    # 2. 检查是否支持分布式锁
    lock = WebhookTaskReminder::CacheLock.new
    probe_key = "redmine_webhook:test_lock:#{SecureRandom.uuid}"

    result = cache_store.write(probe_key, 'test', expires_in: 5, unless_exist: true)
    if result == true
      puts "✓ 缓存存储支持 unless_exist (支持分布式锁)"
    elsif result == false
      puts "✓ 缓存存储支持 unless_exist (支持分布式锁)，但key已存在"
    else
      puts "✗ 缓存存储不支持 unless_exist (不支持分布式锁)"
    end

    cache_store.delete(probe_key) rescue nil
    puts

    # 3. 测试锁的原子性
    puts '测试锁的原子性 (并发测试)...'
    test_key = "redmine_webhook:test_lock:#{SecureRandom.uuid}"

    # 模拟两个进程同时尝试获取锁
    thread1 = Thread.new do
      token1 = lock.acquire(test_key, ttl: 10)
      if token1
        puts "  线程1: 获取锁成功, token=#{token1}"
        sleep 2
        puts "  线程1: 释放锁"
        cache_store.delete(test_key)
      else
        puts "  线程1: 获取锁失败 (被其他线程占用)"
      end
    end

    thread2 = Thread.new do
      sleep 0.5  # 稍微延迟，模拟并发
      token2 = lock.acquire(test_key, ttl: 10)
      if token2
        puts "  线程2: 获取锁成功, token=#{token2}"
        sleep 1
        puts "  线程2: 释放锁"
        cache_store.delete(test_key)
      else
        puts "  线程2: 获取锁失败 (被其他线程占用) ✓ 正确行为"
      end
    end

    thread1.join
    thread2.join

    cache_store.delete(test_key) rescue nil
    puts

    # 4. 检查建议
    puts '=== 配置建议 ==='
    case cache_store.class.name
    when 'ActiveSupport::Cache::RedisCacheStore'
      puts '✓ 使用 Redis 缓存，支持分布式锁，适合多机部署'
      puts '  建议配置: config.cache_store = :redis_cache_store, { url: ENV["REDIS_URL"] }'
    when 'ActiveSupport::Cache::MemCacheStore'
      puts '✓ 使用 Memcached 缓存，支持分布式锁，适合多机部署'
      puts '  建议配置: config.cache_store = :mem_cache_store, "memcached1", "memcached2"'
    when 'ActiveSupport::Cache::FileStore'
      puts '⚠ 使用文件缓存，不支持分布式锁'
      puts '  不建议在多机部署环境中使用！'
      puts '  建议切换到 Redis 或 Memcached'
    when 'ActiveSupport::Cache::MemoryStore'
      puts '⚠ 使用内存缓存，不支持分布式锁'
      puts '  不建议在多机部署环境中使用！'
      puts '  建议切换到 Redis 或 Memcached'
    else
      puts "? 未知的缓存存储类型: #{cache_store.class.name}"
      puts '  请检查是否支持 unless_exist 参数'
    end
    puts

    # 5. 检查多机部署的注意事项
    puts '=== 多机部署注意事项 ==='
    puts '1. 确保使用 Redis 或 Memcached 作为缓存后端'
    puts '2. 所有实例必须连接到同一个缓存服务器'
    puts '3. Redis URL: ENV["REDIS_URL"] 或 config/database.yml'
    puts '4. 缓存命名空间必须一致（默认: redmine_webhook）'
    puts '5. 检查日志中的 [CacheLock] 信息确认锁是否正常工作'
    puts
  end

  desc '清理任务提醒锁'
  task clear_locks: :environment do
    puts '=== 清理任务提醒锁 ==='

    unless Rails.cache.is_a?(ActiveSupport::Cache::RedisCacheStore) ||
           Rails.cache.is_a?(ActiveSupport::Cache::MemCacheStore)
      puts '警告: 当前缓存存储不支持扫描操作，无法清理锁'
      exit
    end

    # 尝试清理所有任务提醒相关的锁
    # 注意：这个操作依赖于缓存后端的实现
    puts '正在清理任务提醒锁...'

    # Redis 特定实现
    if Rails.cache.is_a?(ActiveSupport::Cache::RedisCacheStore)
      redis = Rails.cache.redis
      keys = redis.keys("redmine_webhook:task_reminder:sent:*")
      if keys.any?
        deleted = redis.del(keys)
        puts "✓ 已清理 #{deleted} 个锁"
        puts "  锁的 key: #{keys.inspect}"
      else
        puts "没有找到任务提醒锁"
      end
    else
      puts '当前缓存存储不支持批量清理锁'
    end
  end
end

module WebhookTaskReminder
  class CacheLock
    def initialize(cache: Rails.cache)
      @cache = cache
    end

    # 依赖支持 unless_exist 的 cache store（RedisCacheStore/MemCacheStore）。
    # 如果不支持，会回退到非严格原子方式（仍尽量避免重复执行）。
    def acquire(key, ttl:)
      value = "#{Process.pid}-#{Thread.current.object_id}-#{Time.now.to_f}"

      if supports_unless_exist?
        return @cache.write(key, value, expires_in: ttl, unless_exist: true) ? value : nil
      end

      # fallback：不是严格原子，适用于 MemoryStore（单进程）或低并发场景
      return nil if @cache.exist?(key)
      @cache.write(key, value, expires_in: ttl)
      value
    rescue StandardError
      nil
    end

    private

    def supports_unless_exist?
      @supports_unless_exist ||= begin
        # Rails cache store 的 write 支持 unless_exist 时不会抛错，但不同 store 行为不同；
        # 用一次探测写入来判断（使用极短 TTL 且随机 key）。
        probe_key = "redmine_webhook:lock_probe:#{SecureRandom.hex(8)}"
        ok = @cache.write(probe_key, '1', expires_in: 1.second, unless_exist: true)
        @cache.delete(probe_key) rescue nil
        ok == true || ok == false
      rescue StandardError
        false
      end
    end
  end
end


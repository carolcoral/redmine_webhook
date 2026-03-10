# 分布式锁实现，确保多服务器环境下只有一个实例执行任务提醒
class TaskReminderDistributedLock
  LOCK_KEY = 'task_reminder:lock'
  LOCK_TIMEOUT = 300  # 5分钟超时

  class << self
    def acquire_lock(project_id)
      return false unless project_id.present?

      key = "#{LOCK_KEY}:#{project_id}"
      current_time = Time.now.to_i

      # 检查是否已存在锁且未过期
      existing_lock = Rails.cache.read(key)
      if existing_lock && (current_time - existing_lock[:timestamp]) < LOCK_TIMEOUT
        Rails.logger.info "[TaskReminderLock] Lock already exists for project #{project_id}, skipping"
        return false
      end

      # 尝试获取锁
      lock_data = {
        timestamp: current_time,
        hostname: hostname,
        pid: pid
      }

      Rails.cache.write(key, lock_data, expires_in: LOCK_TIMEOUT.seconds)
      Rails.logger.info "[TaskReminderLock] Lock acquired for project #{project_id} by #{hostname}:#{pid}"
      true
    rescue => e
      Rails.logger.error "[TaskReminderLock] Failed to acquire lock: #{e.message}"
      false
    end

    def release_lock(project_id)
      return false unless project_id.present?

      key = "#{LOCK_KEY}:#{project_id}"
      Rails.cache.delete(key)
      Rails.logger.info "[TaskReminderLock] Lock released for project #{project_id}"
      true
    rescue => e
      Rails.logger.error "[TaskReminderLock] Failed to release lock: #{e.message}"
      false
    end

    def cleanup_expired_locks
      # 清理所有过期的锁
      current_time = Time.now.to_i
      Rails.logger.info "[TaskReminderLock] Cleaning up expired locks..."
      # Rails cache 自动过期，这里只记录日志
    end

    private

    def hostname
      @hostname ||= Socket.gethostname rescue 'unknown'
    end

    def pid
      @pid ||= Process.pid
    end
  end
end

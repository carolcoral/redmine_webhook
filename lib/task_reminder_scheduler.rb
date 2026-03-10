require 'rufus-scheduler'

# 确保分布式锁类被加载
require File.expand_path('../task_reminder_distributed_lock', __FILE__)

class TaskReminderScheduler
  class << self
    attr_reader :scheduler

    def start
      return if running?

      @scheduler = Rufus::Scheduler.new

      # 每分钟检查一次是否有需要发送的提醒
      @scheduler.every('1m') do
        Rails.logger.info "[TaskReminderScheduler] Running periodic check..."
        begin
          TaskReminderService.check_and_send_reminders
        rescue => e
          Rails.logger.error "[TaskReminderScheduler] Error in reminder check: #{e.message}"
          Rails.logger.error e.backtrace.join("\n")
        end
      end

      Rails.logger.info "[TaskReminderScheduler] Started"
    end

    def stop
      return unless running?

      @scheduler.shutdown
      @scheduler = nil

      Rails.logger.info "[TaskReminderScheduler] Stopped"
    end

    def running?
      !@scheduler.nil?
    end

    def restart
      stop if running?
      start
    end
  end
end

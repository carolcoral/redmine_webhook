# Task Reminder Scheduler Configuration
# 配置每分钟执行一次任务提醒检查，匹配用户设置的提醒时间

require 'rufus-scheduler'

Rails.application.config.after_initialize do
  Rails.logger.info "[TaskReminder] ==========================================="
  Rails.logger.info "[TaskReminder] Task Reminder Scheduler Configuration"
  Rails.logger.info "[TaskReminder] Rails environment: #{Rails.env}"
  Rails.logger.info "[TaskReminder] ==========================================="

  # 只在生产环境或开发环境运行定时任务
  if Rails.env.production? || Rails.env.development?
    Rails.logger.info "[TaskReminder] Environment check passed: #{Rails.env}"
    Rails.logger.info "[TaskReminder] Initializing task reminder scheduler"

    # 创建调度器
    scheduler = Rufus::Scheduler.singleton

    # 检查调度器是否已存在
    existing_jobs = scheduler.jobs
    Rails.logger.info "[TaskReminder] Existing jobs before initialization: #{existing_jobs.inspect}"

    # 每分钟执行一次任务提醒检查
    scheduler.cron '* * * * *' do
      begin
        Rails.logger.info "[TaskReminder] ==========================================="
        Rails.logger.info "[TaskReminder] Executing scheduled task reminder check at #{Time.now}"
        Rails.logger.info "[TaskReminder] ==========================================="
        TaskReminderService.check_and_send_reminders
      rescue => e
        Rails.logger.error "[TaskReminder] ==========================================="
        Rails.logger.error "[TaskReminder] Error in scheduled task: #{e.message}"
        Rails.logger.error "[TaskReminder] Error backtrace: #{e.backtrace.first(10).join("\n")}"
        Rails.logger.error "[TaskReminder] ==========================================="
      end
    end

    # 输出所有配置的任务
    all_jobs = scheduler.jobs
    Rails.logger.info "[TaskReminder] ==========================================="
    Rails.logger.info "[TaskReminder] Task Reminder Scheduler Configuration Summary"
    Rails.logger.info "[TaskReminder] Environment: #{Rails.env}"
    Rails.logger.info "[TaskReminder] Total jobs scheduled: #{all_jobs.count}"
    all_jobs.each_with_index do |job, index|
      Rails.logger.info "[TaskReminder] Job #{index + 1}: #{job.inspect}"
    end
    Rails.logger.info "[TaskReminder] ==========================================="

    Rails.logger.info "[TaskReminder] Task reminder scheduler configured for every minute check"
    Rails.logger.info "[TaskReminder] Each project will be checked at its configured reminder time"
    Rails.logger.info "[TaskReminder] Cron expression: '* * * * *' (every minute)"
  else
    Rails.logger.warn "[TaskReminder] ==========================================="
    Rails.logger.warn "[TaskReminder] Task reminder scheduler SKIPPED - Environment: #{Rails.env}"
    Rails.logger.warn "[TaskReminder] Task reminder scheduler only runs in production or development"
    Rails.logger.warn "[TaskReminder] ==========================================="
  end
end

# 确保服务器重启时关闭调度器
at_exit do
  Rails.logger.info "[TaskReminder] ==========================================="
  Rails.logger.info "[TaskReminder] Shutting down task reminder scheduler"
  Rails.logger.info "[TaskReminder] ==========================================="

  scheduler = Rufus::Scheduler.singleton
  scheduler.shutdown
end

# Task Reminder Scheduler Configuration
# 配置每分钟执行一次任务提醒检查，匹配用户设置的提醒时间

require 'rufus-scheduler'

Rails.application.config.after_initialize do
  # 只在生产环境或开发环境运行定时任务
  if Rails.env.production? || Rails.env.development?
    Rails.logger.info "[TaskReminder] Initializing task reminder scheduler"

    # 创建调度器
    scheduler = Rufus::Scheduler.singleton

    # 每分钟执行一次任务提醒检查
    scheduler.cron '* * * * *' do
      begin
        Rails.logger.info "[TaskReminder] Executing scheduled task reminder check"
        TaskReminderService.check_and_send_reminders
      rescue => e
        Rails.logger.error "[TaskReminder] Error in scheduled task: #{e.message}"
        Rails.logger.error e.backtrace.join("\n")
      end
    end

    Rails.logger.info "[TaskReminder] Task reminder scheduler configured for every minute check"
    Rails.logger.info "[TaskReminder] Each project will be checked at its configured reminder time"
  end
end

# 确保服务器重启时关闭调度器
at_exit { Rufus::Scheduler.singleton.shutdown }

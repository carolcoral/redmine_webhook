# Task Reminder Scheduler Configuration
# 配置每天早上9点执行任务提醒检查

require 'rufus-scheduler'

Rails.application.config.after_initialize do
  # 只在生产环境或开发环境运行定时任务
  if Rails.env.production? || Rails.env.development?
    Rails.logger.info "[TaskReminder] Initializing task reminder scheduler"

    # 创建调度器
    scheduler = Rufus::Scheduler.singleton

    # 每天早上9点执行任务提醒检查
    scheduler.cron '0 9 * * *' do
      begin
        Rails.logger.info "[TaskReminder] Executing scheduled task reminder check"
        TaskReminderService.check_and_send_reminders
      rescue => e
        Rails.logger.error "[TaskReminder] Error in scheduled task: #{e.message}"
        Rails.logger.error e.backtrace.join("\n")
      end
    end

    Rails.logger.info "[TaskReminder] Task reminder scheduler configured for daily 9:00 AM check"
  end
end

# 确保服务器重启时关闭调度器
at_exit { Rufus::Scheduler.singleton.shutdown }

# Task Reminder Scheduler Configuration
# 配置每分钟执行一次任务提醒检查，始终运行
# 任务提醒的启用状态在TaskReminderService中判断

require 'rufus-scheduler'

# 创建调度器的全局变量
$task_reminder_scheduler = nil

Rails.application.config.after_initialize do
  Rails.logger.info "[TaskReminder] ==========================================="
  Rails.logger.info "[TaskReminder] Task Reminder Scheduler Configuration"
  Rails.logger.info "[TaskReminder] Rails environment: #{Rails.env}"
  Rails.logger.info "[TaskReminder] ==========================================="

  # 始终启动定时任务（不受任务提醒启用状态影响）
  Rails.logger.info "[TaskReminder] ==========================================="
  Rails.logger.info "[TaskReminder] Starting task reminder scheduler (always enabled)"
  Rails.logger.info "[TaskReminder] ==========================================="

  # 创建调度器
  $task_reminder_scheduler = Rufus::Scheduler.new

  # 检查调度器是否成功创建
  Rails.logger.info "[TaskReminder] ==========================================="
  Rails.logger.info "[TaskReminder] Scheduler instance created: #{$task_reminder_scheduler.class.name}"
  Rails.logger.info "[TaskReminder] Scheduler object_id: #{$task_reminder_scheduler.object_id}"
  Rails.logger.info "[TaskReminder] ==========================================="

  # 检查是否已经有调度任务在运行
  existing_jobs = $task_reminder_scheduler.jobs
  Rails.logger.info "[TaskReminder] ==========================================="
  Rails.logger.info "[TaskReminder] Existing jobs before initialization: #{existing_jobs.inspect}"
  Rails.logger.info "[TaskReminder] ==========================================="

  # 每分钟执行一次任务提醒检查
  $task_reminder_scheduler.cron '* * *' do
    begin
      Rails.logger.info "[TaskReminder] ==========================================="
      Rails.logger.info "[TaskReminder] Executing scheduled task reminder check at #{Time.now}"
      Rails.logger.info "[TaskReminder] Current time: #{Time.now.strftime('%Y-%m-%d %H:%M:%S')}"
      Rails.logger.info "[TaskReminder] ==========================================="
      TaskReminderService.check_and_send_reminders
    rescue => e
      Rails.logger.error "[TaskReminder] ==========================================="
      Rails.logger.error "[TaskReminder] Error in scheduled task: #{e.message}"
      Rails.logger.error "[TaskReminder] Error backtrace: #{e.backtrace.first(10).join("\n")}"
      Rails.logger.error "[TaskReminder] ==========================================="
    end
  end

  # 输出配置的任务
  all_jobs = $task_reminder_scheduler.jobs
  Rails.logger.info "[TaskReminder] ==========================================="
  Rails.logger.info "[TaskReminder] Task Reminder Scheduler Configuration Summary"
  Rails.logger.info "[TaskReminder] Environment: #{Rails.env}"
  Rails.logger.info "[TaskReminder] Total jobs scheduled: #{all_jobs.count}"
  all_jobs.each_with_index do |job, index|
    Rails.logger.info "[TaskReminder] Job #{index + 1}: #{job.inspect}"
    end
  Rails.logger.info "[TaskReminder] ==========================================="

  Rails.logger.info "[TaskReminder] Task reminder scheduler configured for every minute check"
  Rails.logger.info "[TaskReminder] Task reminder service will check projects at configured reminder times"
  Rails.logger.info "[TaskReminder] Cron expression: '* * * *' (every minute)"
  Rails.logger.info "[TaskReminder] ==========================================="

  # 启动调度器
  begin
    $task_reminder_scheduler.start
    Rails.logger.info "[TaskReminder] ==========================================="
    Rails.logger.info "[TaskReminder] Scheduler started successfully"
    Rails.logger.info "[TaskReminder] ==========================================="
  rescue => e
    Rails.logger.error "[TaskReminder] ==========================================="
    Rails.logger.error "[TaskReminder] FATAL: Failed to start scheduler: #{e.message}"
    Rails.logger.error "[TaskReminder] Error backtrace: #{e.backtrace.join("\n")}"
    Rails.logger.error "[TaskReminder] ==========================================="
    raise
  end
end

# 确保服务器重启时关闭调度器
at_exit do
  Rails.logger.info "[TaskReminder] ==========================================="
  Rails.logger.info "[TaskReminder] Shutting down task reminder scheduler"
  Rails.logger.info "[TaskReminder] ==========================================="

  # 使用全局变量访问调度器
  if $task_reminder_scheduler
    $task_reminder_scheduler.shutdown(:wait)
    Rails.logger.info "[TaskReminder] Scheduler shut down successfully"
  else
    Rails.logger.warn "[TaskReminder] Scheduler was nil, nothing to shut down"
  end
end

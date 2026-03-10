namespace :task_reminder do
  desc '执行任务提醒检查'
  task check: :environment do
    Rails.logger.info "[Rake] Starting task reminder check..."
    begin
      TaskReminderService.check_and_send_reminders
      Rails.logger.info "[Rake] Task reminder check completed"
    rescue => e
      Rails.logger.error "[Rake] Task reminder check failed: #{e.message}"
      Rails.logger.error e.backtrace.join("\n")
      exit 1
    end
  end

  desc '启动任务提醒定时器（开发环境）'
  task start_scheduler: :environment do
    Rails.logger.info "[Rake] Starting task reminder scheduler..."
    TaskReminderScheduler.start

    # 保持进程运行
    loop do
      sleep 60
    end
  end

  desc '获取并缓存节假日数据'
  task fetch_holidays: :environment do
    year = ENV['YEAR']&.to_i || Time.now.year
    Rails.logger.info "[Rake] Fetching holiday data for year #{year}..."
    if HolidayCache.fetch_and_cache(year)
      Rails.logger.info "[Rake] Holiday data fetched and cached successfully"
    else
      Rails.logger.error "[Rake] Failed to fetch holiday data"
      exit 1
    end
  end

  desc '清理过期的节假日缓存'
  task cleanup_cache: :environment do
    Rails.logger.info "[Rake] Cleaning up expired holiday cache..."
    HolidayCache.cleanup_old_cache
    Rails.logger.info "[Rake] Cleanup completed"
  end

  desc '查看当前任务提醒配置'
  task show_configs: :environment do
    puts "\n" + "="*60
    puts "任务提醒配置列表"
    puts "="*60

    TaskReminder.all.each do |reminder|
      puts "\n项目ID: #{reminder.project_id}"
      puts "项目名称: #{reminder.project.name rescue 'Unknown'}"
      puts "启用状态: #{reminder.enabled? ? '是' : '否'}"
      puts "提醒时间: #{format('%02d:%02d', reminder.remind_hour, reminder.remind_minute)}"
      puts "时区: #{reminder.timezone}"
      puts "-" * 40
    end

    puts "\n总计: #{TaskReminder.count} 个配置"
    puts "="*60 + "\n"
  end

  desc '测试任务提醒（发送到指定项目）'
  task test: :environment do
    project_id = ENV['PROJECT_ID']
    unless project_id
      puts "Usage: rake task_reminder:test PROJECT_ID=123"
      exit 1
    end

    puts "Testing task reminder for project #{project_id}..."
    project = Project.find_by(id: project_id)
    unless project
      puts "Project not found"
      exit 1
    end

    reminder = TaskReminder.for_project(project)
    puts "Project: #{project.name}"
    puts "Reminder enabled: #{reminder.enabled?}"
    puts "Sending test reminder..."

    TaskReminderService.send_reminder(reminder)
    puts "Test reminder sent"
  end
end

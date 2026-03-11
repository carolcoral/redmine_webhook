namespace :webhook do
  desc '测试任务提醒逻辑（不发送实际消息）'
  task test_reminder: :environment do
    puts '=== 任务提醒逻辑测试 ==='
    puts

    # 获取一个启用了任务提醒的项目
    config = WebhookConfig.where(task_reminder_enabled: true).first
    unless config
      puts '未找到启用了任务提醒的配置'
      puts '请先在某个项目的webhook设置中启用任务提醒'
      exit
    end

    project = config.project
    puts "测试项目: #{project.name} (ID: #{project.id})"
    puts "提醒时间: #{config.task_reminder_hour}:#{config.task_reminder_minute}"
    puts

    # 模拟获取"在岗"用户
    runner = WebhookTaskReminder::Runner.new
    on_duty_users = runner.send(:fetch_on_duty_project_users, project, config)

    if on_duty_users.empty?
      puts '未找到"在岗"用户'
      exit
    end

    puts "找到 #{on_duty_users.count} 个\"在岗\"用户:"
    on_duty_users.each do |u|
      puts "  - #{u.name} (ID: #{u.id}, 登录: #{u.login})"
    end
    puts

    # 查询每个用户的未关闭任务数
    user_ids = on_duty_users.map(&:id)
    open_assigned_counts = Issue
      .joins(:status)
      .where(project_id: project.id, assigned_to_id: user_ids)
      .where(issue_statuses: { is_closed: false })
      .group(:assigned_to_id)
      .count

    puts "未关闭任务统计:"
    on_duty_users.each do |u|
      task_count = open_assigned_counts[u.id].to_i
      status = task_count > 0 ? "有 #{task_count} 个未关闭任务" : "无未关闭任务"
      puts "  - #{u.name} (ID: #{u.id}): #{status}"
    end
    puts

    # 筛选需要提醒的用户
    no_task_users = on_duty_users.select { |u| open_assigned_counts[u.id].to_i <= 0 }

    if no_task_users.empty?
      puts '没有需要提醒的用户（所有"在岗"用户都有未关闭任务）'
      exit
    end

    puts "需要提醒的用户 (#{no_task_users.count} 个):"
    no_task_users.each do |u|
      puts "  - #{u.name} (ID: #{u.id})"
    end
    puts

    # 查询手机号
    puts "手机号查询结果:"
    phone_field = CustomField.find_by(type: 'UserCustomField', name: '手机号')
    if phone_field
      values = CustomValue
        .where(customized_type: 'Principal', custom_field_id: phone_field.id, customized_id: no_task_users.map(&:id))
        .pluck(:customized_id, :value)
        .to_h

      no_task_users.each do |u|
        phone = values[u.id].to_s.strip
        phone_display = phone.present? ? phone : "未设置"
        puts "  - #{u.name} (ID: #{u.id}): #{phone_display}"
      end
    else
      puts '  未找到"手机号"自定义字段'
      no_task_users.each do |u|
        puts "  - #{u.name} (ID: #{u.id}): 未设置"
      end
    end
    puts

    puts '=== 测试完成 ==='
    puts "注意: 此测试不会实际发送钉钉消息"
    puts "如果需要实际发送消息，请等待到达设置的提醒时间，或手动调整服务器时间"
  end

  desc '手动触发指定项目的任务提醒（测试用）'
  task trigger_reminder: :environment do
    puts '=== 手动触发任务提醒 ==='
    puts

    project_id = ENV['PROJECT_ID']
    unless project_id
      puts '使用方法: rake webhook:trigger_reminder PROJECT_ID=xxx'
      puts 'PROJECT_ID 为项目ID（可以在项目设置页面查看）'
      exit
    end

    project = Project.find_by(id: project_id)
    unless project
      puts "未找到ID为 #{project_id} 的项目"
      exit
    end

    config = WebhookConfig.for_project(project)
    unless config.task_reminder_enabled
      puts "项目 #{project.name} 未启用任务提醒"
      exit
    end

    puts "项目: #{project.name} (ID: #{project.id})"
    puts "提醒时间: #{config.task_reminder_hour}:#{config.task_reminder_minute}"
    puts

    runner = WebhookTaskReminder::Runner.new
    now = Time.now

    puts "开始执行任务提醒..."
    runner.send(:run_for_project, config, now)

    puts "任务提醒执行完成，请查看日志和钉钉消息"
  end
end

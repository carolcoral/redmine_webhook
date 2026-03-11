namespace :webhook do
  desc '测试子项目同步功能'
  task test_sync: :environment do
    puts '=== 子项目同步测试 ==='
    puts

    # 查找有子项目的项目
    projects_with_children = Project.where.not(parent_id: nil).limit(5)

    if projects_with_children.empty?
      puts '未找到有子项目的项目'
      exit
    end

    parent_project = projects_with_children.first
    puts "测试项目: #{parent_project.name} (ID: #{parent_project.id})"
    puts

    # 获取父项目的webhook配置
    webhook_config = WebhookConfig.for_project(parent_project)
    puts "父项目Webhook配置:"
    puts "  Webhook URL: #{webhook_config.webhook_url}"
    puts "  Enabled: #{webhook_config.enabled}"
    puts "  Task Reminder Enabled: #{webhook_config.task_reminder_enabled}"
    puts "  Task Reminder Template: #{webhook_config.task_reminder_template.inspect}"
    puts

    # 查找子项目
    sub_projects = Project.where(parent_id: parent_project.id)
    puts "子项目数量: #{sub_projects.count}"
    puts

    if sub_projects.empty?
      puts '未找到子项目'
      exit
    end

    # 测试同步到第一个子项目
    sub_project = sub_projects.first
    puts "测试同步到子项目: #{sub_project.name} (ID: #{sub_project.id})"
    puts

    # 检查子项目的webhook配置
    sub_config_before = WebhookConfig.where(project_id: sub_project.id).first
    if sub_config_before
      puts "同步前的子项目配置:"
      puts "  Task Reminder Template: #{sub_config_before.task_reminder_template.inspect}"
    else
      puts "同步前子项目没有配置"
    end
    puts

    # 模拟同步操作
    config_attributes = {
      webhook_url: webhook_config.webhook_url,
      secret_token: webhook_config.secret_token,
      enabled: webhook_config.enabled,
      enabled_statuses: webhook_config.enabled_statuses,
      status_templates: webhook_config.status_templates,
      task_reminder_enabled: webhook_config.task_reminder_enabled,
      task_reminder_hour: webhook_config.task_reminder_hour,
      task_reminder_minute: webhook_config.task_reminder_minute,
      task_reminder_template: webhook_config.task_reminder_template,
      work_status_field_name: webhook_config.work_status_field_name,
      work_status_on_duty_value: webhook_config.work_status_on_duty_value,
      updated_at: Time.now
    }

    puts "准备同步的配置属性:"
    config_attributes.each do |key, value|
      puts "  #{key}: #{value.inspect}"
    end
    puts

    # 检查字段是否存在
    existing_columns = WebhookConfig.column_names
    task_reminder_fields = %w[task_reminder_enabled task_reminder_hour task_reminder_minute task_reminder_template work_status_field_name work_status_on_duty_value]
    missing_fields = task_reminder_fields.reject { |field| existing_columns.include?(field) }

    puts "数据库字段检查:"
    puts "  存在的字段: #{existing_columns.length} 个"
    puts "  缺失的任务提醒字段: #{missing_fields.inspect}"
    puts

    if missing_fields.any?
      puts '警告: 数据库中缺少任务提醒字段，这些字段将不会被同步'
      puts '建议运行: rake webhook:ensure_task_reminder_fields'
      puts
    end
  end
end

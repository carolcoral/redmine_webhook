class TaskReminderService
  # 检查并发送任务提醒
  def self.check_and_send_reminders
    Rails.logger.info "[TaskReminder] Starting task reminder check at #{Time.now}"

    # 获取所有启用任务提醒的项目
    enabled_reminders = TaskReminder.where(enabled: true)
    Rails.logger.info "[TaskReminder] Found #{enabled_reminders.count} projects with reminders enabled"

    enabled_reminders.each do |reminder|
      check_project_reminder(reminder)
    end

    Rails.logger.info "[TaskReminder] Task reminder check completed"
  end

  # 检查单个项目的任务提醒
  def self.check_project_reminder(reminder)
    project = reminder.project
    return unless project

    Rails.logger.info "[TaskReminder] Checking project: #{project.name}"

    # 检查节假日
    today = Date.today
    return unless HolidayService.should_remind?(today)

    Rails.logger.info "[TaskReminder] Date #{today} is a workday, proceeding with reminder check"

    # 获取项目成员（排除休假人员）
    members = get_active_members(project)
    Rails.logger.info "[TaskReminder] Found #{members.count} active members in project"

    members.each do |member|
      check_user_reminder(project, member, reminder)
    end
  end

  # 获取项目活跃成员（工作状态为在岗）
  def self.get_active_members(project)
    # 查询自定义字段"工作状态"的字段ID
    work_status_field = CustomField.find_by(
      type: 'UserCustomField',
      name: '工作状态'
    )
    return project.members unless work_status_field

    # 查询工作状态为"在岗"的用户
    active_member_ids = CustomValue.where(
      customized_type: 'Principal',
      custom_field_id: work_status_field.id,
      value: '在岗'
    ).pluck(:customized_id)

    # 筛选项目成员
    project.members.where(user_id: active_member_ids)
  rescue => e
    Rails.logger.error "[TaskReminder] Error filtering members: #{e.message}"
    project.members  # 出错时返回所有成员
  end

  # 检查单个用户的任务提醒
  def self.check_user_reminder(project, member, reminder)
    return unless member.user

    user = member.user
    Rails.logger.info "[TaskReminder] Checking user: #{user.name}"

    # 检查用户是否有未完成的指派任务
    issues = get_user_assigned_issues(project, user)

    if issues.empty?
      # 没有任务，发送提醒
      send_reminder_to_user(project, user, reminder)
      Rails.logger.info "[TaskReminder] User #{user.name} has no assigned tasks, reminder sent"
    else
      Rails.logger.info "[TaskReminder] User #{user.name} has #{issues.count} assigned tasks, skipping reminder"
    end
  end

  # 获取用户的指派任务（非DONE状态）
  def self.get_user_assigned_issues(project, user)
    # 获取DONE状态的ID
    done_status = IssueStatus.find_by(name: 'DONE')
    done_status_id = done_status&.id || 0

    # 查询用户的指派任务（非DONE状态）
    project.issues.where(
      assigned_to_id: user.id
    ).where.not(
      status_id: done_status_id
    )
  end

  # 发送提醒给用户
  def self.send_reminder_to_user(project, user, reminder)
    # 获取项目的webhook配置
    webhook_config = WebhookConfig.for_project(project)
    return unless webhook_config&.enabled?

    # 获取用户手机号
    phone = get_user_phone(user.id)

    # 构建提醒消息
    message = build_reminder_message(project, user, phone)

    # 发送到钉钉
    send_to_dingtalk(webhook_config.webhook_url, message, webhook_config.secret_token, phone)
  end

  # 获取用户手机号
  def self.get_user_phone(user_id)
    phone_field = CustomField.find_by(type: 'UserCustomField', name: '手机号')
    return nil unless phone_field

    phone_value = CustomValue.find_by(
      customized_type: 'Principal',
      customized_id: user_id,
      custom_field_id: phone_field.id
    )

    phone_value&.value&.to_s&.strip
  end

  # 构建提醒消息
  def self.build_reminder_message(project, user, phone)
    message_text = "📋 任务提醒\n\n"
    message_text += "#{user.name}，您好！\n\n"
    message_text += "当前没有指派给您的待办任务。\n"
    message_text += "项目：#{project.name}\n"

    if phone.present?
      message_text += " @#{phone}"
    else
      message_text += " @#{user.name}"
    end

    message_text += "\n\n请登录Redmine查看任务详情。"

    {
      msgtype: 'text',
      text: {
        content: message_text
      }
    }
  end

  # 发送到钉钉
  def self.send_to_dingtalk(webhook_url, message, secret_token = nil, phone = nil)
    uri = URI.parse(webhook_url)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true if uri.scheme == 'https'

    # 构建at参数
    at_info = {
      isAtAll: false,
      atMobiles: phone.present? ? [phone] : [],
      atDingtalkIds: [],
      atUserIds: []
    }

    # 添加签名
    if secret_token.present?
      timestamp = (Time.now.to_f * 1000).to_i
      sign = generate_sign(timestamp, secret_token)
      params = URI.decode_www_form(uri.query || '').to_h
      params['timestamp'] = timestamp
      params['sign'] = sign
      uri.query = URI.encode_www_form(params)
    end

    request = Net::HTTP::Post.new(uri.request_uri)
    request.content_type = 'application/json'
    request.body = { msgtype: message[:msgtype], text: message[:text], at: at_info }.to_json

    response = http.request(request)
    Rails.logger.info "[TaskReminder] DingTalk response: #{response.code}"
  end

  # 生成签名
  def self.generate_sign(timestamp, secret)
    string_to_sign = "#{timestamp}\n#{secret}"
    hash = OpenSSL::HMAC.digest('SHA256', secret, string_to_sign)
    Base64.encode64(hash).strip
  end
end

class TaskReminderService
  # 检查并发送任务提醒
  def self.check_and_send_reminders
    check_time = Time.now
    Rails.logger.info "[TaskReminder] ========== Task Reminder Check Started at #{check_time} =========="
    Rails.logger.info "[TaskReminder] Check time in UTC: #{check_time.utc}"

    # 获取所有启用任务提醒的项目
    enabled_reminders = TaskReminder.where(enabled: true)
    Rails.logger.info "[TaskReminder] Found #{enabled_reminders.count} projects with reminders enabled"

    if enabled_reminders.empty?
      Rails.logger.info "[TaskReminder] No projects with reminders enabled, skipping check"
      Rails.logger.info "[TaskReminder] ========== Task Reminder Check Completed =========="
      return
    end

    # 输出每个启用的项目信息
    enabled_reminders.each do |reminder|
      Rails.logger.info "[TaskReminder] - Project: #{reminder.project&.name} (ID: #{reminder.project_id}), Reminder Time: #{reminder.formatted_reminder_time}"
    end

    enabled_reminders.each do |reminder|
      check_project_reminder(reminder)
    end

    Rails.logger.info "[TaskReminder] ========== Task Reminder Check Completed =========="
  end

  # 检查单个项目的任务提醒
  def self.check_project_reminder(reminder)
    project = reminder.project
    return unless project

    Rails.logger.info "[TaskReminder] ========== Checking Project: #{project.name} (ID: #{project.id}) =========="

    # 检查节假日
    today = Date.today
    Rails.logger.info "[TaskReminder] Today: #{today} (#{today.strftime('%A')})"

    unless HolidayService.should_remind?(today)
      Rails.logger.info "[TaskReminder] Date #{today} is a holiday, skipping reminder for project #{project.name}"
      return
    end

    Rails.logger.info "[TaskReminder] Date #{today} is a workday, proceeding with reminder check for project #{project.name}"

    # 获取项目成员（排除休假人员）
    members = get_active_members(project)
    Rails.logger.info "[TaskReminder] Found #{members.count} active members in project #{project.name}"
    Rails.logger.info "[TaskReminder] Active members: #{members.map { |m| m.user&.name || 'Unknown' }.join(', ')}"

    if members.empty?
      Rails.logger.warn "[TaskReminder] No active members found in project #{project.name}, skipping reminder"
      return
    end

    Rails.logger.info "[TaskReminder] Starting to check each member for tasks..."
    members.each do |member|
      check_user_reminder(project, member, reminder)
    end

    Rails.logger.info "[TaskReminder] ========== Project #{project.name} check completed =========="
  end

  # 获取项目活跃成员（工作状态为在岗）
  def self.get_active_members(project)
    Rails.logger.info "[TaskReminder] Filtering active members for project #{project.name}..."

    # 查询自定义字段"工作状态"的字段ID
    work_status_field = CustomField.find_by(
      type: 'UserCustomField',
      name: '工作状态'
    )

    unless work_status_field
      Rails.logger.warn "[TaskReminder] '工作状态' custom field not found, returning all members"
      Rails.logger.info "[TaskReminder] Total project members: #{project.members.count}"
      return project.members
    end

    Rails.logger.info "[TaskReminder] '工作状态' custom field found (ID: #{work_status_field.id})"

    # 查询工作状态为"在岗"的用户
    active_member_ids = CustomValue.where(
      customized_type: 'Principal',
      custom_field_id: work_status_field.id,
      value: '在岗'
    ).pluck(:customized_id)

    Rails.logger.info "[TaskReminder] Found #{active_member_ids.count} users with '在岗' status"
    Rails.logger.info "[TaskReminder] Active user IDs: #{active_member_ids.join(', ')}"

    # 筛选项目成员
    active_members = project.members.where(user_id: active_member_ids)
    Rails.logger.info "[TaskReminder] Active members in project #{project.name}: #{active_members.count}"

    # 输出每个活跃成员的详细信息
    active_members.includes(:user).each do |member|
      user = member.user
      Rails.logger.info "[TaskReminder]   - Member: #{user&.name || 'Unknown'} (ID: #{member.id}, User ID: #{member.user_id}), Role: #{member.roles.map(&:name).join(', ')}"
    end

    active_members
  rescue => e
    Rails.logger.error "[TaskReminder] Error filtering members: #{e.message}"
    Rails.logger.error "[TaskReminder] Error backtrace: #{e.backtrace.first(5).join("\n")}"
    Rails.logger.warn "[TaskReminder] Returning all members due to error"
    project.members  # 出错时返回所有成员
  end

  # 检查单个用户的任务提醒
  def self.check_user_reminder(project, member, reminder)
    return unless member.user

    user = member.user
    Rails.logger.info "[TaskReminder] Checking user: #{user.name} (ID: #{user.id})"

    # 检查用户是否有未完成的指派任务
    issues = get_user_assigned_issues(project, user)

    if issues.empty?
      # 没有任务，发送提醒
      Rails.logger.info "[TaskReminder] ✅ User #{user.name} has NO assigned tasks - SENDING REMINDER"
      send_reminder_to_user(project, user, reminder)
      Rails.logger.info "[TaskReminder] ✅ Reminder sent to user: #{user.name}"
    else
      Rails.logger.info "[TaskReminder] ⏭️ User #{user.name} has #{issues.count} assigned task(s), skipping reminder"
      # 输出用户的任务列表
      issues.includes(:status, :priority, :tracker).each do |issue|
        Rails.logger.info "[TaskReminder]    - Task ##{issue.id}: #{issue.subject}, Status: #{issue.status&.name}, Priority: #{issue.priority&.name}, Tracker: #{issue.tracker&.name}"
      end
    end
  end

  # 获取用户的指派任务（非DONE状态）
  def self.get_user_assigned_issues(project, user)
    # 获取DONE状态的ID
    done_status = IssueStatus.find_by(name: 'DONE')
    done_status_id = done_status&.id || 0

    Rails.logger.debug "[TaskReminder] DONE status ID: #{done_status_id}"

    # 查询用户的指派任务（非DONE状态）
    issues = project.issues.where(
      assigned_to_id: user.id
    ).where.not(
      status_id: done_status_id
    )

    Rails.logger.debug "[TaskReminder] Found #{issues.count} assigned issues for user #{user.name}"
    issues
  end

  # 发送提醒给用户
  def self.send_reminder_to_user(project, user, reminder)
    Rails.logger.info "[TaskReminder] Sending reminder to user: #{user.name}"

    # 获取项目的webhook配置
    webhook_config = WebhookConfig.for_project(project)
    unless webhook_config&.enabled?
      Rails.logger.warn "[TaskReminder] Webhook not enabled for project #{project.name}, cannot send reminder to #{user.name}"
      return
    end

    Rails.logger.info "[TaskReminder] Webhook enabled for project #{project.name}"

    # 获取用户手机号
    phone = get_user_phone(user.id)
    Rails.logger.info "[TaskReminder] User #{user.name} phone: #{phone || 'Not available'}"

    # 构建提醒消息
    message = build_reminder_message(project, user, phone)
    Rails.logger.info "[TaskReminder] Reminder message built: #{message[:text][:content][0..100]}..."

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
    Rails.logger.info "[TaskReminder] Sending message to DingTalk..."
    Rails.logger.info "[TaskReminder] Webhook URL: #{webhook_url}"
    Rails.logger.info "[TaskReminder] Secret token: #{secret_token.present? ? 'Yes' : 'No'}"
    Rails.logger.info "[TaskReminder] Phone for @mention: #{phone || 'None'}"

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

    if response.code == '200'
      Rails.logger.info "[TaskReminder] ✅ DingTalk message sent successfully (HTTP #{response.code})"
      Rails.logger.debug "[TaskReminder] Response body: #{response.body}"
    else
      Rails.logger.error "[TaskReminder] ❌ DingTalk message failed (HTTP #{response.code})"
      Rails.logger.error "[TaskReminder] Response body: #{response.body}"
    end
  rescue => e
    Rails.logger.error "[TaskReminder] ❌ Error sending DingTalk message: #{e.message}"
    Rails.logger.error "[TaskReminder] Error backtrace: #{e.backtrace.first(5).join("\n")}"
  end

  # 生成签名
  def self.generate_sign(timestamp, secret)
    string_to_sign = "#{timestamp}\n#{secret}"
    hash = OpenSSL::HMAC.digest('SHA256', secret, string_to_sign)
    Base64.encode64(hash).strip
  end
end

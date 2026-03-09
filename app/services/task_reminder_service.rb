class TaskReminderService
  # 分布式锁的缓存键前缀和过期时间
  LOCK_KEY_PREFIX = 'task_reminder_lock'
  LOCK_EXPIRY_SECONDS = 300  # 锁过期时间：5分钟

  # 检查并发送任务提醒（在指定时间点调用）
  def self.check_and_send_reminders
    check_time = Time.now
    current_time_str = check_time.strftime('%H:%M')
    current_date_str = check_time.strftime('%Y-%m-%d')

    Rails.logger.info "[TaskReminder] ========== Task Reminder Check Started at #{check_time} =========="
    Rails.logger.info "[TaskReminder] Check time in UTC: #{check_time.utc}"
    Rails.logger.info "[TaskReminder] Current time (HH:mm): #{current_time_str}"
    Rails.logger.info "[TaskReminder] Current date (YYYY-MM-DD): #{current_date_str}"

    # 获取所有启用任务提醒且时间匹配的项目
    enabled_reminders = TaskReminder.where(enabled: true)
    Rails.logger.info "[TaskReminder] Found #{enabled_reminders.count} projects with reminders enabled"

    # 筛选出当前时间匹配的项目
    matching_reminders = enabled_reminders.select do |reminder|
      reminder.formatted_reminder_time == current_time_str
    end

    Rails.logger.info "[TaskReminder] Found #{matching_reminders.count} projects with reminder time matching current time (#{current_time_str})"

    if matching_reminders.empty?
      Rails.logger.info "[TaskReminder] No projects need reminder at this time, skipping check"
      Rails.logger.info "[TaskReminder] ========== Task Reminder Check Completed =========="
      return
    end

    # 输出每个匹配的项目信息
    matching_reminders.each do |reminder|
      Rails.logger.info "[TaskReminder] - Project: #{reminder.project&.name} (ID: #{reminder.project_id}), Reminder Time: #{reminder.formatted_reminder_time}"
    end

    # 对每个项目分别获取锁并处理
    matching_reminders.each do |reminder|
      check_project_with_lock(reminder, current_date_str, current_time_str)
    end

    Rails.logger.info "[TaskReminder] ========== Task Reminder Check Completed =========="
  end

  # 检查单个项目的任务提醒（带分布式锁）
  def self.check_project_with_lock(reminder, date_str, time_str)
    project = reminder.project
    return unless project

    # 为每个项目创建独立的锁键
    lock_key = "#{LOCK_KEY_PREFIX}_project_#{project.id}_#{date_str}_#{time_str}"
    Rails.logger.info "[TaskReminder] Attempting to acquire distributed lock for project #{project.name}: #{lock_key}"

    # 尝试获取分布式锁
    unless acquire_lock(lock_key)
      Rails.logger.info "[TaskReminder] Another instance is already processing reminder for project #{project.name}, skipping"
      return
    end

    Rails.logger.info "[TaskReminder] Distributed lock acquired for project #{project.name}"

    begin
      # 调用原有的项目检查方法
      check_project_reminder(reminder)
    ensure
      # 释放锁
      release_lock(lock_key)
    end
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

    # 收集所有需要提醒的用户（没有非"已关闭"状态的任务）
    users_to_remind = []
    members.each do |member|
      next unless member.user

      user = member.user
      Rails.logger.info "[TaskReminder] Checking user: #{user.name} (ID: #{user.id})"

      # 检查用户是否有未关闭的任务
      issues = get_user_assigned_issues(project, user)

      if issues.empty?
        # 没有任务，需要提醒
        Rails.logger.info "[TaskReminder] ✅ User #{user.name} has NO active tasks - WILL REMIND"
        users_to_remind << user
      else
        Rails.logger.info "[TaskReminder] ⏭️ User #{user.name} has #{issues.count} active task(s), skipping reminder"
        # 输出用户的任务列表
        issues.includes(:status, :priority, :tracker).each do |issue|
          Rails.logger.info "[TaskReminder]    - Task ##{issue.id}: #{issue.subject}, Status: #{issue.status&.name}, Priority: #{issue.priority&.name}, Tracker: #{issue.tracker&.name}"
        end
      end
    end

    Rails.logger.info "[TaskReminder] Total users to remind: #{users_to_remind.count}"

    if users_to_remind.empty?
      Rails.logger.info "[TaskReminder] No users need reminder in project #{project.name}"
      Rails.logger.info "[TaskReminder] ========== Project #{project.name} check completed =========="
      return
    end

    # 获取所有需要提醒的用户的手机号
    users_with_phones = users_to_remind.map do |user|
      phone = get_user_phone(user.id)
      {
        user: user,
        phone: phone
      }
    end

    Rails.logger.info "[TaskReminder] Users with phone info: #{users_with_phones.map { |u| "#{u[:user].name}(#{u[:phone] || 'No Phone'})" }.join(', ')}"

    # 批量发送提醒
    send_batch_reminder(project, users_with_phones, reminder)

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

  # 批量发送提醒
  def self.send_batch_reminder(project, users_with_phones, reminder)
    Rails.logger.info "[TaskReminder] Sending batch reminder to #{users_with_phones.count} users"

    # 获取项目的webhook配置
    webhook_config = WebhookConfig.for_project(project)
    unless webhook_config&.enabled?
      Rails.logger.warn "[TaskReminder] Webhook not enabled for project #{project.name}, cannot send reminder"
      return
    end

    Rails.logger.info "[TaskReminder] Webhook enabled for project #{project.name}"

    # 构建批量提醒消息
    message = build_batch_reminder_message(project, users_with_phones)
    Rails.logger.info "[TaskReminder] Batch reminder message built: #{message[:text][:content][0..100]}..."

    # 提取所有手机号用于@提醒
    phones = users_with_phones.map { |u| u[:phone] }.compact

    # 发送到钉钉
    send_to_dingtalk(webhook_config.webhook_url, message, webhook_config.secret_token, phones)

    Rails.logger.info "[TaskReminder] ✅ Batch reminder sent to #{users_with_phones.count} users"
  end

  # 获取用户的指派任务（非"已关闭"状态）
  def self.get_user_assigned_issues(project, user)
    # 获取"已关闭"状态的ID
    closed_status = IssueStatus.find_by(name: '已关闭')
    closed_status_id = closed_status&.id || 0

    Rails.logger.debug "[TaskReminder] Closed status ID: #{closed_status_id}"

    # 查询用户的指派任务（非"已关闭"状态）
    issues = project.issues.where(
      assigned_to_id: user.id
    ).where.not(
      status_id: closed_status_id
    )

    Rails.logger.debug "[TaskReminder] Found #{issues.count} assigned issues for user #{user.name}"
    issues
  end

  # 构建批量提醒消息
  def self.build_batch_reminder_message(project, users_with_phones)
    # 固定的提醒语句
    message_text = "⚠️ 任务提醒\n\n"
    message_text += "以下成员当前没有指派给他们的待办任务，请及时分配任务：\n\n"

    # 列出所有需要提醒的用户
    users_with_phones.each do |user_info|
      user = user_info[:user]
      phone = user_info[:phone]

      if phone.present?
        message_text += "@#{phone} (#{user.name})\n"
      else
        message_text += "@#{user.name}\n"
      end
    end

    message_text += "\n项目：#{project.name}"

    {
      msgtype: 'text',
      text: {
        content: message_text
      }
    }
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

  # 发送到钉钉
  def self.send_to_dingtalk(webhook_url, message, secret_token = nil, phones = [])
    Rails.logger.info "[TaskReminder] Sending message to DingTalk..."
    Rails.logger.info "[TaskReminder] Webhook URL: #{webhook_url}"
    Rails.logger.info "[TaskReminder] Secret token: #{secret_token.present? ? 'Yes' : 'No'}"
    Rails.logger.info "[TaskReminder] Phones for @mention: #{phones.present? ? phones.join(', ') : 'None'}"

    uri = URI.parse(webhook_url)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true if uri.scheme == 'https'

    # 构建at参数（支持批量@）
    at_info = {
      isAtAll: false,
      atMobiles: phones || [],
      atDingtalkIds: [],
      atUserIds: []
    }

    Rails.logger.info "[TaskReminder] @Mention info: #{at_info}"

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

  # 获取分布式锁
  def self.acquire_lock(lock_key)
    # 使用Rails.cache的原子操作实现分布式锁
    # 如果键不存在，设置锁并返回true
    # 如果键已存在，返回false
    Rails.cache.write(lock_key, true, unless_exist: true, expires_in: LOCK_EXPIRY_SECONDS.seconds)
  end

  # 释放分布式锁
  def self.release_lock(lock_key)
    Rails.cache.delete(lock_key)
    Rails.logger.info "[TaskReminder] Distributed lock released: #{lock_key}"
  rescue => e
    Rails.logger.error "[TaskReminder] Error releasing lock: #{e.message}"
    # 即使释放失败也不抛出异常，避免影响主流程
  end
end

require 'net/http'
require 'json'
require 'socket'

class TaskReminderService
  def self.check_and_send_reminders
    Rails.logger.info "[TaskReminder] Starting reminder check..."

    # 检查今天是否需要发送提醒
    today = Date.today
    unless HolidayCache.should_work?(today)
      Rails.logger.info "[TaskReminder] Today is holiday or weekend, skipping reminder"
      return
    end

    # 获取所有启用了任务提醒的项目配置
    TaskReminder.where(enabled: true).find_each do |reminder|
      Rails.logger.info "[TaskReminder] Checking reminder for project #{reminder.project_id}"

      # 检查当前时间是否在配置的提醒时间
      unless should_send_now?(reminder)
        Rails.logger.info "[TaskReminder] Not yet time to send reminder for project #{reminder.project_id}"
        next
      end

      # 使用分布式锁，确保多服务器环境下只有一个实例执行
      unless TaskReminderDistributedLock.acquire_lock(reminder.project_id)
        Rails.logger.info "[TaskReminder] Another instance is processing reminder for project #{reminder.project_id}, skipping"
        next
      end

      begin
        # 再次检查时间（防止锁等待期间时间已过）
        if should_send_now?(reminder)
          send_reminder(reminder)
        else
          Rails.logger.info "[TaskReminder] Time passed while waiting for lock for project #{reminder.project_id}"
        end
      ensure
        # 释放锁
        TaskReminderDistributedLock.release_lock(reminder.project_id)
      end
    end

    Rails.logger.info "[TaskReminder] Reminder check completed"
  end

  def self.should_send_now?(reminder)
    current_time = Time.now.in_time_zone(reminder.timezone)

    # 检查是否在配置的时间
    current_time.hour == reminder.remind_hour && current_time.minute == reminder.remind_minute
  end

  def self.send_reminder(reminder)
    project = reminder.project

    # 获取webhook配置
    webhook_config = WebhookConfig.for_project(project)
    unless webhook_config.enabled?
      Rails.logger.warn "[TaskReminder] Webhook not enabled for project #{project.name}"
      return
    end

    # 查找无任务的成员
    users_without_tasks = find_users_without_tasks(project)

    return if users_without_tasks.empty?

    # 构建提醒消息
    message = build_reminder_message(project, users_without_tasks, reminder.reminder_template)

    # 发送到钉钉
    send_to_dingtalk(webhook_config, message, users_without_tasks)
  end

  def self.find_users_without_tasks(project)
    # 获取项目中所有成员
    members = project.members.includes(:user, :roles)

    users_without_tasks = []

    members.each do |member|
      user = member.user
      next unless user.active?  # 用户必须是激活状态

      # 检查用户的工作状态（通过自定义字段或状态字段）
      next if user_on_leave?(user)

      # 检查用户是否有被指派的任务（不管任务状态如何）
      # 如果用户没有任何被指派的任务，或者所有任务都已关闭，则需要提醒
      unless user_has_assigned_tasks?(project, user)
        users_without_tasks << user
      end
    end

    users_without_tasks
  end

  def self.user_on_leave?(user)
    # 检查用户是否休假
    # 通过自定义字段"工作状态"判断
    status_field = CustomField.find_by(type: 'UserCustomField', name: '工作状态')
    return false unless status_field

    status_value = CustomValue.find_by(
      customized_type: 'Principal',
      customized_id: user.id,
      custom_field_id: status_field.id
    )

    # 如果状态为"休假"或其他不在岗状态，返回true
    status_value.present? && %w[休假 离岗 请假].include?(status_value.value)
  end

  def self.user_has_assigned_tasks?(project, user)
    # 检查用户是否有被指派的任务
    # 如果用户没有任何被指派的任务，返回false（需要提醒）
    # 如果用户有被指派的任务，检查是否有未关闭的任务
    # 如果所有被指派的任务都已关闭，返回false（需要提醒）
    # 如果有任何一个任务未关闭，返回true（不需要提醒）
    issues = Issue.where(
      project_id: project.id,
      assigned_to_id: user.id
    )

    # 如果没有任何被指派的任务，需要提醒
    return false if issues.empty?

    # 如果有被指派的任务，检查是否有未关闭的任务
    issues.joins(:status).where.not(is_closed: true).exists?
  end

  def self.build_reminder_message(project, users, template)
    # 构建用户列表
    user_list = users.map do |user|
      # 尝试获取手机号用于@提醒
      phone = get_user_phone(user.id)
      if phone.present?
        "@#{phone}"
      else
        user.name
      end
    end.join('、')

    # 替换模板中的占位符
    message = template.dup
    message.gsub!('${project}', project.name)
    message.gsub!('${user_list}', user_list)
    message.gsub!('${date}', Date.today.to_s)
    message.gsub!('${count}', users.count.to_s)

    message
  end

  def self.send_to_dingtalk(webhook_config, message, users)
    # 提取手机号用于@提醒
    mobiles = []
    users.each do |user|
      phone = get_user_phone(user.id)
      mobiles << phone if phone.present?
    end

    # 构建钉钉消息
    webhook_notifier = WebhookNotifier.new(webhook_config)

    # 构建消息payload
    is_markdown = message.match?(/[#*`_\[\]]/) || message.match?(/<\/?(div|p|strong|b|i|u|a|img|table|ul|ol|li|h\d|br|hr|pre|code|span)[^>]*>/i)

    payload = if is_markdown
      {
        msgtype: 'markdown',
        markdown: {
          title: "任务提醒",
          text: message
        },
        at: {
          isAtAll: false,
          atMobiles: mobiles,
          atDingtalkIds: [],
          atUserIds: []
        }
      }
    else
      {
        msgtype: 'text',
        text: {
          content: message
        },
        at: {
          isAtAll: false,
          atMobiles: mobiles,
          atDingtalkIds: [],
          atUserIds: []
        }
      }
    end

    # 发送消息
    send_webhook_request(webhook_config, payload)
  end

  def self.send_webhook_request(webhook_config, payload)
    require 'uri'
    require 'net/http'
    require 'openssl'
    require 'base64'

    uri = URI.parse(webhook_config.webhook_url)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true if uri.scheme == 'https'

    final_uri = uri.dup

    # 添加签名
    if webhook_config.secret_token.present?
      timestamp = (Time.now.to_f * 1000).to_i
      sign = generate_sign(timestamp, webhook_config.secret_token)

      params = URI.decode_www_form(uri.query || '').to_h
      params['timestamp'] = timestamp
      params['sign'] = sign
      final_uri.query = URI.encode_www_form(params)
    end

    request = Net::HTTP::Post.new(final_uri.request_uri)
    request.content_type = 'application/json'
    request.body = payload.to_json

    response = http.request(request)

    if response.code == '200'
      result = JSON.parse(response.body)
      if result['errcode'] == 0
        Rails.logger.info "[TaskReminder] Reminder sent successfully"
        true
      else
        Rails.logger.error "[TaskReminder] DingTalk API error: #{result['errmsg']}"
        false
      end
    else
      Rails.logger.error "[TaskReminder] HTTP error: #{response.code}"
      false
    end
  end

  def self.generate_sign(timestamp, secret)
    string_to_sign = "#{timestamp}\n#{secret}"
    hash = OpenSSL::HMAC.digest('SHA256', secret, string_to_sign)
    Base64.encode64(hash).strip
  end

  def self.get_user_phone(user_id)
    return nil unless user_id.present?

    begin
      phone_field = CustomField.find_by(
        type: 'UserCustomField',
        name: '手机号'
      )

      return nil unless phone_field.present?

      phone_value = CustomValue.find_by(
        customized_type: 'Principal',
        customized_id: user_id,
        custom_field_id: phone_field.id
      )

      if phone_value.present? && phone_value.value.present?
        phone = phone_value.value.to_s.strip
        return phone
      else
        return nil
      end
    rescue => e
      Rails.logger.error "[TaskReminder] 获取用户手机号失败: #{e.message}"
      return nil
    end
  end
end

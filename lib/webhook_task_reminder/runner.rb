require 'active_support/time'

module WebhookTaskReminder
  class Runner
    DEFAULT_TEMPLATE = "【${project}】任务提醒（${date}）\n以下成员当前没有被指派的未关闭任务：\n${users}".freeze

    def initialize(
      logger: Rails.logger,
      cache: Rails.cache,
      holiday_calendar: HolidayCalendar.new,
      lock: CacheLock.new
    )
      @logger = logger
      @cache = cache
      @holiday_calendar = holiday_calendar
      @lock = lock
    end

    def tick(now: nil)
      time_zone = Setting.respond_to?(:time_zone) ? Setting.time_zone : nil
      now = now || (time_zone.present? ? Time.use_zone(time_zone) { Time.zone.now } : Time.now)
      date = now.to_date

      return unless @holiday_calendar.workday?(date)

      # 获取启用了任务提醒的配置
      configs = if WebhookConfig.column_names.include?('task_reminder_enabled')
        WebhookConfig.where(task_reminder_enabled: true)
      else
        # 如果数据库字段不存在，返回空结果
        WebhookConfig.none
      end

      configs.includes(:project).find_each do |config|
          next unless config.enabled?
          next unless config.project&.module_enabled?(:webhook)

          if due_now?(config, now)
            run_for_project(config, now)
          end
        end
    rescue StandardError => e
      @logger.error "[WebhookTaskReminder] tick failed: #{e.class}:#{e.message}"
    end

    private

    def due_now?(config, now)
      now.hour == config.task_reminder_hour.to_i && now.min == config.task_reminder_minute.to_i
    end

    def run_for_project(config, now)
      project = config.project
      key = sent_lock_key(project.id, now)

      token = @lock.acquire(key, ttl: 26.hours)
      return unless token

      on_duty_users = fetch_on_duty_project_users(project, config)
      return if on_duty_users.empty?

      user_ids = on_duty_users.map(&:id)
      open_assigned_counts = Issue
        .joins(:status)
        .where(project_id: project.id, assigned_to_id: user_ids)
        .where(issue_statuses: { is_closed: false })
        .group(:assigned_to_id)
        .count

      no_task_users = on_duty_users.select { |u| open_assigned_counts[u.id].to_i <= 0 }
      return if no_task_users.empty?

      message = build_message(config, project, now, no_task_users)
      WebhookNotifier.send_custom_message(config, message)
    rescue StandardError => e
      @logger.error "[WebhookTaskReminder] run_for_project failed: project_id=#{project&.id} err=#{e.class}:#{e.message}"
    end

    def sent_lock_key(project_id, now)
      date_str = now.to_date.strftime('%Y-%m-%d')
      hm = format('%02d%02d', now.hour, now.min)
      "redmine_webhook:task_reminder:sent:project:#{project_id}:#{date_str}:#{hm}"
    end

    def fetch_on_duty_project_users(project, config)
      users = User
        .joins(:memberships)
        .where(members: { project_id: project.id })
        .where(status: User::STATUS_ACTIVE)
        .distinct

      field_name = config.work_status_field_name.to_s.strip
      on_duty_value = config.work_status_on_duty_value.to_s.strip

      return users.to_a if field_name.blank? || on_duty_value.blank?

      status_field = CustomField.find_by(type: 'UserCustomField', name: field_name)
      return users.to_a unless status_field

      values = CustomValue
        .where(customized_type: 'Principal', custom_field_id: status_field.id, customized_id: users.select(:id))
        .pluck(:customized_id, :value)
        .to_h

      users.to_a.select { |u| values[u.id].to_s.strip == on_duty_value }
    rescue StandardError => e
      @logger.error "[WebhookTaskReminder] fetch_on_duty_project_users failed: project_id=#{project.id} err=#{e.class}:#{e.message}"
      []
    end

    def build_message(config, project, now, users)
      template = config.task_reminder_template.to_s
      template = DEFAULT_TEMPLATE if template.blank?

      date_str = now.strftime('%Y-%m-%d')
      users_text = users.map { |u| "- #{u.name}" }.join("\n")

      text = template.dup
      text.gsub!('${project}', project.name.to_s)
      text.gsub!('${date}', date_str)
      text.gsub!('${users}', users_text)

      at_mobiles = lookup_phones(users)

      # 为了保证 @ 生效，提醒消息默认走 text（DingTalk 的 markdown @ 行为不稳定）
      {
        msgtype: 'text',
        text: { content: text },
        at: {
          isAtAll: false,
          atMobiles: at_mobiles
        }
      }
    end

    def lookup_phones(users)
      phone_field = CustomField.find_by(type: 'UserCustomField', name: '手机号')
      return [] unless phone_field

      values = CustomValue
        .where(customized_type: 'Principal', custom_field_id: phone_field.id, customized_id: users.map(&:id))
        .pluck(:customized_id, :value)
        .to_h

      users.map { |u| values[u.id].to_s.strip }.select(&:present?).uniq
    rescue StandardError
      []
    end
  end
end


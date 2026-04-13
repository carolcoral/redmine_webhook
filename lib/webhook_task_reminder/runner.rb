require 'active_support/time'
require 'socket'

module WebhookTaskReminder
  class Runner
    DEFAULT_TEMPLATE = "【${project}】任务提醒（${date}）\n以下成员当前没有被指派的未关闭任务：\n${users}".freeze

    def initialize(
      logger: Rails.logger,
      cache: Rails.cache,
      holiday_calendar: HolidayCalendar.new
    )
      @logger = logger
      @cache = cache
      @holiday_calendar = holiday_calendar
    end

    def tick(now: nil)
      begin
        time_zone = Setting.respond_to?(:time_zone) ? Setting.time_zone : nil
        now = now || (time_zone.present? ? Time.use_zone(time_zone) { Time.zone.now } : Time.now)
        date = now.to_date

        return unless @holiday_calendar.workday?(date)

        # 获取当前服务器的IP地址
        current_ip = get_current_ip
        @logger.info "[WebhookTaskReminder] ============================================"
        @logger.info "[WebhookTaskReminder] Tick started at #{now.strftime('%Y-%m-%d %H:%M:%S')} - Current server IP: #{current_ip}"

        # 检查全局IP白名单（从插件设置中获取）
        plugin_settings = Setting.plugin_redmine_webhook || {}
        whitelist_text = plugin_settings[:ip_whitelist].to_s.strip
        whitelist = whitelist_text.blank? ? [] : whitelist_text.split(/\r?\n/).map(&:strip).reject(&:blank?)

        @logger.info "[WebhookTaskReminder] Configured IP whitelist: #{whitelist.inspect}"

        if whitelist.present?
          if whitelist.include?(current_ip)
            @logger.info "[WebhookTaskReminder] IP #{current_ip} is in whitelist, proceeding with tasks"
          else
            @logger.warn "[WebhookTaskReminder] IP #{current_ip} is NOT in whitelist (#{whitelist.inspect}), skipping all tasks"
            return
          end
        else
          @logger.info "[WebhookTaskReminder] IP whitelist is empty, allowing all IPs (backward compatible)"
        end

        # 获取启用了任务提醒的配置
        configs = if WebhookConfig.column_names.include?('task_reminder_enabled')
          WebhookConfig.where(task_reminder_enabled: true)
        else
          # 如果数据库字段不存在，返回空结果
          WebhookConfig.none
        end

        processed_count = 0
        configs.includes(:project).find_each do |config|
            next unless config.enabled?
            next unless config.project&.module_enabled?(:webhook)

            # 检查是否被子项目禁用规则排除
            next if excluded_by_parent_project?(config)

            if due_now?(config, now)
              # 使用分布式锁防止重复发送（基于项目ID和时间分钟）
              lock_key = "webhook_task_reminder:lock:#{config.project_id}:#{now.strftime('%Y%m%d%H%M')}"
              if acquire_lock(lock_key, 300) # 锁5分钟
                processed_count += 1
                run_for_project(config, now, current_ip)
                release_lock(lock_key)
              else
                @logger.info "[WebhookTaskReminder] Skipping project #{config.project_id} - already processed in this minute"
              end
            end
          end

        @logger.info "[WebhookTaskReminder] Tick completed - processed #{processed_count} projects, server IP: #{current_ip}"
        @logger.info "[WebhookTaskReminder] ============================================"
      rescue StandardError => e
        @logger.error "[WebhookTaskReminder] tick failed: #{e.class}:#{e.message}"
        @logger.error e.backtrace.first(10).join("\n")
      end
    end

    private

    # 获取当前服务器的IP地址
    def get_current_ip
      # 优先从环境变量获取（方便Docker和云环境配置）
      return ENV['WEBHOOK_TASK_REMINDER_IP'] if ENV['WEBHOOK_TASK_REMINDER_IP'].present?

      begin
        # 使用UDP socket获取本机IP（不实际发送数据）
        udp = UDPSocket.new
        udp.connect('8.8.8.8', 1)
        ip = udp.addr.last
        udp.close
        ip
      rescue => e
        @logger.warn "[WebhookTaskReminder] Failed to get IP via UDP: #{e.message}"
        # 回退到hostname方式
        IPSocket.getaddress(Socket.gethostname)
      end
    end

    # 检查当前IP是否在白名单中（从全局插件设置中获取）
    def ip_allowed?(current_ip)
      # 从全局插件设置中获取IP白名单
      plugin_settings = Setting.plugin_redmine_webhook || {}
      whitelist_text = plugin_settings[:ip_whitelist].to_s.strip

      # 如果白名单为空或未设置，允许所有IP执行（向后兼容）
      if whitelist_text.blank?
        @logger.debug "[WebhookTaskReminder] IP whitelist is empty, allowing all IPs"
        return true
      end

      # 将多行文本转换为IP数组
      whitelist = whitelist_text.split(/\r?\n/).map(&:strip).reject(&:blank?)

      # 检查当前IP是否在白名单中
      allowed = whitelist.include?(current_ip)
      @logger.debug "[WebhookTaskReminder] IP check: #{current_ip} in whitelist #{whitelist.inspect} = #{allowed}"
      allowed
    end

    # 获取分布式锁（基于Rails.cache）
    def acquire_lock(lock_key, ttl_seconds = 300)
      begin
        # 使用 fetch 并设置过期时间实现锁
        # 如果 key 不存在则设置并返回 true，如果存在则返回 false
        lock_value = Time.now.to_i.to_s
        if @cache.fetch(lock_key, expires_in: ttl_seconds) { lock_value }
          # 检查是否是刚刚获取的锁（避免删除他人持有的锁）
          current = @cache.read(lock_key)
          if current == lock_value
            @logger.debug "[WebhookTaskReminder] Acquired lock: #{lock_key}"
            return true
          end
        end
        @logger.debug "[WebhookTaskReminder] Failed to acquire lock (already held): #{lock_key}"
        false
      rescue => e
        @logger.warn "[WebhookTaskReminder] Lock error #{lock_key}: #{e.message}"
        true # 失败时允许执行，避免完全阻塞
      end
    end

    # 释放分布式锁
    def release_lock(lock_key)
      begin
        @cache.delete(lock_key)
        @logger.debug "[WebhookTaskReminder] Released lock: #{lock_key}"
      rescue => e
        @logger.warn "[WebhookTaskReminder] Failed to release lock #{lock_key}: #{e.message}"
      end
    end

    def due_now?(config, now)
      now.hour == config.task_reminder_hour.to_i && now.min == config.task_reminder_minute.to_i
    end

    def run_for_project(config, now, current_ip)
      begin
        project = config.project

        # 获取所有相关项目：当前项目、所有父项目、所有子项目
        project_ids = get_related_project_ids(project)

        on_duty_users = fetch_on_duty_project_users(project, config)
        return if on_duty_users.empty?

        user_ids = on_duty_users.map(&:id)
        open_assigned_counts = Issue
          .joins(:status)
          .where(project_id: project_ids, assigned_to_id: user_ids)
          .where(issue_statuses: { is_closed: false })
          .group(:assigned_to_id)
          .count

        no_task_users = on_duty_users.select { |u| open_assigned_counts[u.id].to_i <= 0 }
        return if no_task_users.empty?

        @logger.info "[WebhookTaskReminder] Sending reminder for project #{project.id}: #{no_task_users.count} users - #{no_task_users.map(&:name).join(', ')}"

        message = build_message(config, project, now, no_task_users)
        result = WebhookNotifier.send_custom_message(config, message)

        if result
          @logger.info "[WebhookTaskReminder] Task reminder sent successfully for project #{project.id}"
        else
          @logger.error "[WebhookTaskReminder] Failed to send task reminder for project #{project.id}"
          send_alert(config, "任务提醒发送失败", "项目：#{project.name}\n时间：#{now.strftime('%Y-%m-%d %H:%M')}\n执行IP：#{current_ip}\n错误：Webhook发送失败")
        end
      rescue StandardError => e
        @logger.error "[WebhookTaskReminder] run_for_project failed: project_id=#{project&.id} err=#{e.class}:#{e.message}"
        send_alert(config, "任务提醒执行异常", "项目：#{project&.name}\n时间：#{now.strftime('%Y-%m-%d %H:%M')}\n执行IP：#{current_ip}\n异常：#{e.class}\n消息：#{e.message}\n\n堆栈：\n#{e.backtrace.first(5).join("\n")}")
        raise
      end
    end

    def get_related_project_ids(project)
      ids = [project.id]

      # 获取所有父项目
      parent = project.parent
      while parent
        ids << parent.id
        parent = parent.parent
      end

      # 获取所有子项目（递归）
      ids += get_all_sub_project_ids(project)

      ids.uniq
    end

    def get_all_sub_project_ids(project)
      ids = []
      children = Project.where(parent_id: project.id)
      children.each do |child|
        ids << child.id
        ids += get_all_sub_project_ids(child)
      end
      ids
    end

    def get_root_project(project)
      return project unless project.parent
      parent = project.parent
      while parent
        return parent unless parent.parent
        parent = parent.parent
      end
      project
    end

    def fetch_on_duty_project_users(project, config)
      begin
        # 获取所有相关项目：当前项目、所有父项目、所有子项目
        project_ids = get_related_project_ids(project)

        # 获取需要提醒的角色
        reminder_roles = config.task_reminder_roles
        # 如果角色列表为空或无效，默认提醒所有角色的用户
        if reminder_roles.blank? || !reminder_roles.is_a?(Array)
          # 只包含非内置角色（排除匿名用户、非成员用户）
          reminder_roles = Role.where(builtin: false).pluck(:id)
        end

        users = User
          .joins(memberships: :member_roles)
          .where(members: { project_id: project_ids })
          .where(member_roles: { role_id: reminder_roles })
          .where(status: User::STATUS_ACTIVE)
          .distinct

        field_name = config.work_status_field_name.to_s.strip
        on_duty_value = config.work_status_on_duty_value.to_s.strip

        # 如果没有配置工作状态字段，默认所有用户都在岗
        return users.to_a if field_name.blank? || on_duty_value.blank?

        status_field = CustomField.find_by(type: 'UserCustomField', name: field_name)
        # 如果找不到工作状态字段，默认所有用户都在岗
        return users.to_a unless status_field

        values = CustomValue
          .where(customized_type: 'Principal', custom_field_id: status_field.id, customized_id: users.select(:id))
          .pluck(:customized_id, :value)
          .to_h

        # 筛选在岗用户：
        # 1. 工作状态值等于设置的在岗值
        # 2. 或者工作状态字段不存在/为空（默认认为在岗）
        users.to_a.select do |u|
          user_status = values[u.id].to_s.strip

          # 如果工作状态为空，默认认为在岗
          user_status.blank? || user_status == on_duty_value
        end
      rescue StandardError => e
        @logger.error "[WebhookTaskReminder] fetch_on_duty_project_users failed: project_id=#{project.id} err=#{e.class}:#{e.message}"
        []
      end
    end

    def build_message(config, project, now, users)
      template = config.task_reminder_template.to_s
      template = DEFAULT_TEMPLATE if template.blank?

      date_str = now.strftime('%Y-%m-%d')
      users_text = users.map { |u| "- #{u.name}" }.join("\n")

      # 使用根项目名称
      root_project = get_root_project(project)
      project_name = root_project ? root_project.name.to_s : project.name.to_s

      text = template.dup
      text.gsub!('${project}', project_name)
      text.gsub!('${date}', date_str)
      text.gsub!('${users}', users_text)

      # 获取用户手机号
      phones_by_user = lookup_phones(users)

      # 区分有手机号和没有手机号的用户
      users_with_phone = users.select { |u| phones_by_user[u.id].present? }
      users_without_phone = users.select { |u| phones_by_user[u.id].blank? }

      at_info = {
        isAtAll: false
      }

      # 检测消息格式（基于原始模板）
      is_markdown = template.match?(/[#*`_\[\]]/) || template.match?(/<\/?(div|p|strong|b|i|u|a|img|table|ul|ol|li|h\d|br|hr|pre|code|span)[^>]*>/i)

      if is_markdown
        # Markdown格式：将@信息直接嵌入到消息文本中
        # 先添加有手机号的用户（@手机号，效果最佳）
        users_with_phone.each do |u|
          phone = phones_by_user[u.id]
          text += " @#{phone}"
        end

        # 再添加没有手机号的用户（@昵称）
        users_without_phone.each do |u|
          text += " @#{u.name}"
        end

        # Markdown的at参数仍然需要手机号（用于强提醒）
        # 注意：如果有多个用户使用相同手机号，atMobiles会自动去重
        # 但消息文本中的@手机号仍然会@到所有人
        at_info[:atMobiles] = users_with_phone.map { |u| phones_by_user[u.id] }.uniq
        at_info[:atDingtalkIds] = []
        at_info[:atUserIds] = []
      else
        # 纯文本格式：使用at参数实现@提醒
        # 有手机号的用户使用atMobiles
        # 注意：如果有多个用户使用相同手机号，atMobiles会自动去重
        # 因此需要在消息文本中为每个用户都添加@手机号或@昵称
        at_info[:atMobiles] = users_with_phone.map { |u| phones_by_user[u.id] }.uniq
        at_info[:atDingtalkIds] = []
        at_info[:atUserIds] = []

        # 在消息文本中添加@信息，确保所有用户都被@到
        # 先添加有手机号的用户
        users_with_phone.each do |u|
          text += " @#{phones_by_user[u.id]}"
        end

        # 再添加没有手机号的用户
        users_without_phone.each do |u|
          text += " @#{u.name}"
        end
      end

      # 为了保证 @ 生效，提醒消息默认走 text（DingTalk 的 markdown @ 行为不稳定）
      {
        msgtype: 'text',
        text: { content: text },
        at: at_info
      }
    end

    def lookup_phones(users)
      begin
        phone_field = CustomField.find_by(type: 'UserCustomField', name: '手机号')
        return {} unless phone_field

        values = CustomValue
          .where(customized_type: 'Principal', custom_field_id: phone_field.id, customized_id: users.map(&:id))
          .pluck(:customized_id, :value)
          .to_h

        # 返回 user_id -> phone 的映射，没有手机号的用户映射为 nil
        user_phones = {}
        users.each do |u|
          user_phones[u.id] = if values[u.id].present?
                                values[u.id].to_s.strip
                              else
                                nil
                              end
        end

        user_phones
      rescue StandardError => e
        @logger.error "[WebhookTaskReminder] lookup_phones failed: #{e.message}"
        {}
      end
    end

    # 发送告警通知
    def send_alert(config, title, content)
      begin
        # 从全局插件设置中获取告警配置
        plugin_settings = Setting.plugin_redmine_webhook || {}
        return unless plugin_settings[:alert_enabled] && plugin_settings[:alert_webhook_url].present?

        message = {
          msgtype: 'text',
          text: {
            content: "【告警】#{title}\n\n#{content}"
          },
          at: {
            isAtAll: false
          }
        }

        # 创建临时配置对象用于发送告警
        alert_config = OpenStruct.new(
          webhook_url: plugin_settings[:alert_webhook_url],
          secret_token: plugin_settings[:alert_secret_token],
          enabled: true,
          project: config.project
        )

        # 使用WebhookNotifier发送告警
        result = WebhookNotifier.send_custom_message(alert_config, message)
        
        if result
          @logger.info "[WebhookTaskReminder] Alert sent successfully: #{title}"
        else
          @logger.error "[WebhookTaskReminder] Failed to send alert: #{title}"
        end
      rescue StandardError => e
        @logger.error "[WebhookTaskReminder] Failed to send alert: #{e.message}"
      end
    end

    # 检查是否被子项目的禁用规则排除
    def excluded_by_parent_project?(config)
      begin
        project = config.project
        return false unless project.parent

        # 检查所有父项目
        parent = project.parent
        while parent
          parent_config = WebhookConfig.find_by(project_id: parent.id)
          if parent_config && parent_config.task_reminder_disable_sub_projects
            @logger.info "[WebhookTaskReminder] Project #{project.id} excluded by parent project #{parent.id} (task_reminder_disable_sub_projects=true)"
            return true
          end
          parent = parent.parent
        end

        false
      rescue StandardError => e
        @logger.error "[WebhookTaskReminder] excluded_by_parent_project? failed: #{e.message}"
        false
      end
    end
  end
end

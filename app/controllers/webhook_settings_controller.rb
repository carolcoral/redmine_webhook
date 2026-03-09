class WebhookSettingsController < ApplicationController
  helper :webhook_settings
  before_action :find_project
  before_action :authorize
  
  require 'ostruct'

  def index
    @webhook_config = WebhookConfig.for_project(@project)
    @task_reminder = TaskReminder.for_project(@project)

    Rails.logger.info "[Webhook] Index: project_id=#{@project.id}"
    Rails.logger.info "[Webhook] Index: @task_reminder=#{@task_reminder.inspect}"
    Rails.logger.info "[Webhook] Index: @task_reminder.enabled=#{@task_reminder.enabled}"
    Rails.logger.info "[Webhook] Index: @task_reminder.reminder_time=#{@task_reminder.reminder_time}"

    @issue_statuses = IssueStatus.sorted.to_a
    @sub_projects = find_all_descendants(@project.id)

    # 为每个子项目标记是否已有webhook配置
    @sub_projects.each do |project|
      project.has_webhook_config = WebhookConfig.where(project_id: project.id).exists?
    end
  end

  def update
    @webhook_config = WebhookConfig.for_project(@project)
    @task_reminder = TaskReminder.for_project(@project)

    # 调试日志：打印接收到的参数
    Rails.logger.info "[Webhook] Received params: #{params.inspect}"
    Rails.logger.info "[Webhook] task_reminder_enabled: #{params[:task_reminder_enabled]}"
    Rails.logger.info "[Webhook] task_reminder_reminder_time: #{params[:task_reminder_reminder_time]}"

    # 确保 enabled_statuses 是数组
    if params[:webhook_config] && params[:webhook_config][:enabled_statuses].present?
      params[:webhook_config][:enabled_statuses] = params[:webhook_config][:enabled_statuses].reject(&:blank?).map(&:to_s)
    end

    success = false
    sync_stats = { created: 0, updated: 0 }

    ActiveRecord::Base.transaction do
      # 更新当前项目的配置
      if @webhook_config.update(webhook_params)
        # 同时更新任务提醒配置
        update_task_reminder

        # 处理子项目同步
        if params[:sub_project_ids].present? && params[:sub_project_ids].any?(&:present?)
          sync_stats = sync_to_sub_projects(params[:sub_project_ids])
        end

        success = true
      else
        raise ActiveRecord::Rollback
      end
    end
    
    if success
      # 构建成功消息
      notice_msg = l(:notice_successful_update)
      if sync_stats[:created] > 0 || sync_stats[:updated] > 0
        sync_msg = l(:notice_sub_projects_synced, count: sync_stats[:created] + sync_stats[:updated])
        notice_msg = "#{notice_msg} #{sync_msg}"
      end
      
      flash[:notice] = notice_msg
      redirect_to project_webhook_settings_path(@project)
    else
      @issue_statuses = IssueStatus.sorted.to_a
      @sub_projects = find_all_descendants(@project.id)
      @task_reminder ||= TaskReminder.for_project(@project)
      render :index
    end
  rescue => e
    Rails.logger.error "[Webhook] Failed to save webhook config: #{e.message}"
    @issue_statuses = IssueStatus.sorted.to_a
    @sub_projects = find_all_descendants(@project.id)
    @task_reminder ||= TaskReminder.for_project(@project)
    render :index
  end

  private

  def find_project
    @project = Project.find(params[:project_id])
  end
  
  # 递归查询所有子项目（包括多层级）
  def find_all_descendants(project_id)
    descendants = []
    
    # 使用CTE递归查询（PostgreSQL和SQLite支持）
    # 对于MySQL需要使用不同的语法
    sql = <<-SQL
      WITH RECURSIVE project_tree AS (
        SELECT id, name, parent_id
        FROM projects
        WHERE parent_id = ?
        UNION ALL
        SELECT p.id, p.name, p.parent_id
        FROM projects p
        INNER JOIN project_tree pt ON p.parent_id = pt.id
      )
      SELECT id, name FROM project_tree
      ORDER BY name
    SQL
    
    begin
      result = ActiveRecord::Base.connection.execute(
        ActiveRecord::Base.send(:sanitize_sql_array, [sql, project_id])
      )
      
      result.map do |row|
        OpenStruct.new(id: row['id'], name: row['name'], has_webhook_config: false)
      end
    rescue => e
      Rails.logger.error "Failed to fetch sub projects: #{e.message}"
      []
    end
  end

  def webhook_params
    # 获取基本参数，明确声明 enabled_statuses 是数组
    permitted = params.require(:webhook_config).permit(
      :webhook_url, :enabled, :secret_token, enabled_statuses: []
    )
    
    # 单独处理 status_templates，因为它包含动态键
    if params[:webhook_config][:status_templates]
      permitted[:status_templates] = params[:webhook_config][:status_templates].to_unsafe_h
    else
      permitted[:status_templates] = {}
    end
    
    # 确保 enabled_statuses 不为 nil（Rails 5+ 中 permit 后的数组参数可能为 nil）
    permitted[:enabled_statuses] ||= []
    # 过滤空值（来自隐藏字段的 ""）
    permitted[:enabled_statuses] = permitted[:enabled_statuses].reject { |v| v.blank? }.map(&:to_s)
    
    permitted
  end

  # 更新任务提醒配置
  def update_task_reminder
    enabled = params[:task_reminder_enabled] == '1'
    reminder_time = params[:task_reminder_reminder_time]

    Rails.logger.info "[Webhook] Updating task reminder: project_id=#{@project.id}, enabled=#{enabled}, reminder_time=#{reminder_time}"
    Rails.logger.info "[Webhook] reminder_time class: #{reminder_time.class}"
    Rails.logger.info "[Webhook] System timezone: #{Time.now.zone}"
    Rails.logger.info "[Webhook] Rails timezone: #{Time.zone.name rescue 'Not configured'}"
    Rails.logger.info "[Webhook] Before update: #{@task_reminder.inspect}"

    # 获取服务器当前时区
    system_timezone = Time.zone.name rescue 'UTC'
    Rails.logger.info "[Webhook] System timezone (Rails.config): #{system_timezone}"

    # 如果reminder_time是字符串，转换为Time对象
    if reminder_time.is_a?(String)
      # 移除可能的秒数部分
      if reminder_time =~ /\A(\d{2}):(\d{2}):(\d{2})\z/
        reminder_time = "#{$1}:#{$2}"
        Rails.logger.info "[Webhook] Removed seconds from time string: #{reminder_time}"
      end

      # 将HH:mm字符串转换为Time对象
      begin
        # 使用Time.zone.parse来解析时间，这样会使用Rails配置的时区
        reminder_time = Time.zone.parse(reminder_time)
        Rails.logger.info "[Webhook] Converted string to Time (Rails Timezone): #{reminder_time}, zone: #{reminder_time.zone}"
        Rails.logger.info "[Webhook] Time as string (HH:mm): #{reminder_time.strftime('%H:%M')}"
        Rails.logger.info "[Webhook] Time in UTC: #{reminder_time.utc}"
      rescue => e
        Rails.logger.error "[Webhook] Failed to parse time: #{e.message}"
        Rails.logger.error "[Webhook] Error backtrace: #{e.backtrace.first(5).join("\n")}"
        reminder_time = Time.zone.parse('09:00')
      end
    end

    # 如果reminder_time为空或无效，使用默认值
    if reminder_time.blank?
      reminder_time = Time.zone.parse('09:00')
      Rails.logger.warn "[Webhook] Invalid or empty reminder_time, using default: #{reminder_time}"
    end

    Rails.logger.info "[Webhook] Final reminder_time value: #{reminder_time}, class: #{reminder_time.class}, zone: #{reminder_time.zone}"
    Rails.logger.info "[Webhook] Final reminder_time (HH:mm): #{reminder_time.strftime('%H:%M')}"

    if @task_reminder.update(enabled: enabled, reminder_time: reminder_time)
      Rails.logger.info "[Webhook] Task reminder updated successfully: enabled=#{@task_reminder.enabled}, time=#{@task_reminder.reminder_time}, zone: #{@task_reminder.reminder_time.zone}"
      Rails.logger.info "[Webhook] After update: #{@task_reminder.inspect}"
      Rails.logger.info "[Webhook] Reminder time in database (should be): #{@task_reminder.reminder_time.strftime('%H:%M')}"
    else
      Rails.logger.error "[Webhook] Failed to update task reminder: #{@task_reminder.errors.full_messages.join(', ')}"
      Rails.logger.error "[Webhook] Task reminder errors: #{@task_reminder.errors.inspect}"
      # 不抛出异常，避免影响主配置的保存
    end
  end

  # 将当前配置同步到选中的子项目
  # 如果子项目已存在配置，则更新；否则创建新配置
  # 返回同步统计信息: { created: X, updated: Y }
  def sync_to_sub_projects(sub_project_ids)
    return { created: 0, updated: 0 } if sub_project_ids.blank?
    
    # 记录同步统计
    created_count = 0
    updated_count = 0
    
    sub_project_ids.each do |project_id|
      begin
        # 获取子项目对象
        sub_project = Project.find_by(id: project_id)
        next unless sub_project
        
        # 检查子项目是否启用了webhook模块
        has_webhook_module = sub_project.module_enabled?(:webhook)
        
        # 获取当前项目的配置数据（用于同步到子项目）
        config_attributes = {
          webhook_url: @webhook_config.webhook_url,
          secret_token: @webhook_config.secret_token,
          # 如果子项目没有启用webhook模块，则禁用webhook
          enabled: has_webhook_module ? @webhook_config.enabled : false,
          enabled_statuses: @webhook_config.enabled_statuses,
          status_templates: @webhook_config.status_templates,
          updated_at: Time.now
        }
        
        # 查找现有配置或初始化新配置
        sub_config = WebhookConfig.find_or_initialize_by(project_id: project_id)
        
        was_new_record = sub_config.new_record?
        
        # 更新配置（这会同时处理新建和更新）
        if sub_config.update(config_attributes)
          if was_new_record
            created_count += 1
            Rails.logger.info "[Webhook] Created new webhook config for sub-project #{project_id} (webhook module enabled: #{has_webhook_module})"
          else
            updated_count += 1
            Rails.logger.info "[Webhook] Updated existing webhook config for sub-project #{project_id} (webhook module enabled: #{has_webhook_module})"
          end
        else
          Rails.logger.error "[Webhook] Failed to sync config to sub-project #{project_id}: #{sub_config.errors.full_messages.join(', ')}"
          raise ActiveRecord::Rollback, "Failed to sync config to sub-project #{project_id}"
        end
      rescue => e
        Rails.logger.error "[Webhook] Exception while syncing to sub-project #{project_id}: #{e.message}"
        raise ActiveRecord::Rollback, "Exception during sync: #{e.message}"
      end
    end
    
    Rails.logger.info "[Webhook] Sync completed: #{created_count} created, #{updated_count} updated"
    
    # 返回同步统计
    { created: created_count, updated: updated_count }
  end
end
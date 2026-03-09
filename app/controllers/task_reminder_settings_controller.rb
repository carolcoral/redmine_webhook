class TaskReminderSettingsController < ApplicationController
  helper :webhook_settings
  before_action :find_project
  before_action :authorize
  layout 'admin'

  def index
    @reminder = TaskReminder.for_project(@project)
  rescue => e
    Rails.logger.error "[TaskReminder] Error loading reminder: #{e.message}"
    flash.now[:error] = "加载配置失败"
    redirect_to project_settings_path(@project)
  end

  def update
    @reminder = TaskReminder.for_project(@project)

    if @reminder.update(reminder_params)
      flash.now[:notice] = "任务提醒配置已更新"
    else
      flash.now[:error] = "更新失败"
    end

    redirect_to action: 'index'
  rescue => e
    Rails.logger.error "[TaskReminder] Error updating reminder: #{e.message}"
    flash.now[:error] = "更新失败"
    redirect_to action: 'index'
  end

  private

  def find_project
    @project = Project.find(params[:project_id])
  end

  def reminder_params
    params.require(:task_reminder).permit(:enabled, :reminder_time)
  end
end

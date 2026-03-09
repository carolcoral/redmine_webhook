class TaskReminder < ActiveRecord::Base
  belongs_to :project

  validates :project, presence: true
  validates :reminder_time, format: { with: /\A([01]\d|2[0-3]):([0-5]\d)\z/, message: "必须为HH:mm格式" }

  # 获取项目的任务提醒配置
  def self.for_project(project)
    find_or_create_by(project: project) do |reminder|
      reminder.reminder_time = '09:00'
      reminder.enabled = false
    end
  end
end

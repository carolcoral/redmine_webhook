class TaskReminder < ActiveRecord::Base
  belongs_to :project

  validates :project, presence: true
  validates :reminder_time, format: { with: /\A([01]\d|2[0-3]):([0-5]\d)\z/, message: "必须为HH:mm格式" }

  # 获取项目的任务提醒配置
  def self.for_project(project)
    reminder = find_or_initialize_by(project: project)

    # 如果是新记录，设置默认值
    if reminder.new_record?
      reminder.reminder_time = '09:00'
      reminder.enabled = false
    # 如果是已存在的记录但字段为nil或空，也设置默认值
    else
      reminder.reminder_time = '09:00' if reminder.reminder_time.nil? || reminder.reminder_time.blank?
      reminder.enabled = false if reminder.enabled.nil?
    end

    reminder
  end
end

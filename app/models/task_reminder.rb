class TaskReminder < ActiveRecord::Base
  belongs_to :project

  validates :project_id, presence: true
  validates :remind_hour, presence: true, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 23 }
  validates :remind_minute, presence: true, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 59 }
  validates :timezone, presence: true, inclusion: { in: ActiveSupport::TimeZone.all.map(&:name) }

  serialize :reminder_template, coder: YAML

  after_initialize do
    self.reminder_template ||= default_reminder_template if self.reminder_template.blank?
    self.timezone ||= default_timezone if self.timezone.blank?
    self.remind_hour ||= 9 if self.remind_hour.blank?
    self.remind_minute ||= 0 if self.remind_minute.blank?
  end

  def self.for_project(project)
    where(project_id: project.id).first_or_initialize
  end

  def enabled?
    enabled
  end

  # 获取下一次提醒时间（根据配置的时间和时区）
  def next_reminder_time
    return nil unless enabled?

    current_time = Time.now.in_time_zone(timezone)
    reminder_time = Time.new(current_time.year, current_time.month, current_time.day, remind_hour, remind_minute, 0, timezone)

    # 如果今天的提醒时间已过，则返回明天的提醒时间
    if current_time > reminder_time
      reminder_time += 1.day
    end

    reminder_time
  end

  private

  def default_reminder_template
    # 在controller中设置，避免这里访问project可能导致的问题
    nil
  end

  def default_timezone
    # 从Redmine配置中获取时区，默认为UTC
    Setting.time_zone.blank? ? 'UTC' : Setting.time_zone
  end
end

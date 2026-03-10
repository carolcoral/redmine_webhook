class TaskReminder < ActiveRecord::Base
  belongs_to :project

  # 只在数据库迁移完成后才启用验证
  validates :project_id, presence: true
  validates :remind_hour, presence: true, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 23 }, if: :column_exists?
  validates :remind_minute, presence: true, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 59 }, if: :column_exists?
  validates :timezone, presence: true, inclusion: { in: ActiveSupport::TimeZone.all.map(&:name) }, if: :column_exists?

  serialize :reminder_template, coder: YAML

  after_initialize do
    # 只在字段存在时才设置默认值
    if column_exists?
      self.reminder_template ||= nil
      self.timezone ||= default_timezone if respond_to?(:timezone) && self.timezone.blank?
      self.remind_hour ||= 9 if respond_to?(:remind_hour) && self.remind_hour.blank?
      self.remind_minute ||= 0 if respond_to?(:remind_minute) && self.remind_minute.blank?
    end
  end

  def self.for_project(project)
    # 检查表是否存在
    return nil unless table_exists?

    where(project_id: project.id).first_or_initialize
  end

  def enabled?
    enabled
  end

  # 获取下一次提醒时间（根据配置的时间和时区）
  def next_reminder_time
    return nil unless enabled?
    return nil unless respond_to?(:timezone)

    current_time = Time.now.in_time_zone(timezone)
    reminder_time = Time.new(current_time.year, current_time.month, current_time.day, remind_hour, remind_minute, 0, timezone)

    # 如果今天的提醒时间已过，则返回明天的提醒时间
    if current_time > reminder_time
      reminder_time += 1.day
    end

    reminder_time
  end

  private

  def column_exists?
    # 检查是否已经完成数据库迁移
    self.class.column_names.include?('timezone')
  end

  def default_reminder_template
    # 在controller中设置，避免这里访问project可能导致的问题
    nil
  end

  def default_timezone
    # 从Redmine配置中获取时区，默认为UTC
    Setting.time_zone.blank? ? 'UTC' : Setting.time_zone
  end
end

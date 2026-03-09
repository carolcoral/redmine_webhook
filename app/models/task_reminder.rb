class TaskReminder < ActiveRecord::Base
  belongs_to :project

  validates :project, presence: true

  # 自定义验证方法，处理Time对象
  validate :reminder_time_format

  # 获取项目的任务提醒配置
  def self.for_project(project)
    reminder = find_or_initialize_by(project: project)

    # 如果是新记录，设置默认值
    if reminder.new_record?
      reminder.reminder_time = parse_time_string('09:00')
      reminder.enabled = false
    # 如果是已存在的记录但字段为nil或空，也设置默认值
    else
      reminder.reminder_time = parse_time_string('09:00') if reminder.reminder_time.nil? || reminder.reminder_time.blank?
      reminder.enabled = false if reminder.enabled.nil?
    end

    reminder
  end

  # 获取格式化的提醒时间（HH:mm格式）
  def formatted_reminder_time
    return '09:00' unless reminder_time
    # 使用服务器当前时区来格式化时间，避免时区转换
    reminder_time.strftime('%H:%M')
  end

  private

  # 验证时间格式
  def reminder_time_format
    return if reminder_time.blank?

    # 如果是Time对象，检查其格式
    if reminder_time.is_a?(Time) || reminder_time.is_a?(DateTime)
      # Time对象总是有效的，不需要额外验证
      return
    end

    # 如果是字符串，检查格式
    if reminder_time.is_a?(String)
      unless reminder_time.match?(/\A([01]\d|2[0-3]):([0-5]\d)\z/)
        errors.add(:reminder_time, "必须为HH:mm格式")
      end
    else
      errors.add(:reminder_time, "必须为HH:mm格式")
    end
  end

  # 将时间字符串解析为Time对象（使用服务器当前时区）
  def self.parse_time_string(time_str)
    # 使用Time.zone.parse来解析时间，这样会使用Rails配置的时区
    Time.zone.parse(time_str)
  end
end

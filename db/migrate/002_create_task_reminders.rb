class CreateTaskReminders < ActiveRecord::Migration[7.2]
  def change
    # 任务提醒设置表
    create_table :task_reminders do |t|
      t.references :project, null: false, foreign_key: true
      t.boolean :enabled, default: false
      t.integer :remind_hour, default: 9  # 提醒小时 (0-23)
      t.integer :remind_minute, default: 0  # 提醒分钟 (0-59)
      t.text :reminder_template  # 提醒消息模板
      t.string :timezone  # 时区
      t.timestamps
    end

    add_index :task_reminders, :project_id, unique: true
    add_index :task_reminders, :enabled

    # 节假日缓存表
    create_table :holiday_cache do |t|
      t.date :date, null: false
      t.string :name  # 节假日名称
      t.string :holiday_type  # 类型: public_holiday(法定假日) 或 transfer_workday(调休工作日)
      t.integer :year  # 年份
      t.timestamps
    end

    add_index :holiday_cache, :date
    add_index :holiday_cache, :year
  end
end

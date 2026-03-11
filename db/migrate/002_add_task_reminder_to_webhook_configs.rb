class AddTaskReminderToWebhookConfigs < ActiveRecord::Migration[7.2]
  def change
    change_table :webhook_configs do |t|
      t.boolean :task_reminder_enabled, null: false, default: false
      t.integer :task_reminder_hour, null: false, default: 9
      t.integer :task_reminder_minute, null: false, default: 0
      t.text :task_reminder_template

      # 用于筛选“在岗”成员的用户自定义字段（UserCustomField）
      t.string :work_status_field_name, null: false, default: '工作状态'
      t.string :work_status_on_duty_value, null: false, default: '在岗'
    end

    add_index :webhook_configs, :task_reminder_enabled
  end
end


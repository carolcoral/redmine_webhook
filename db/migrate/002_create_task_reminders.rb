class CreateTaskReminders < ActiveRecord::Migration[7.0]
  def change
    create_table :task_reminders do |t|
      t.references :project, null: false, foreign_key: true, index: true
      t.boolean :enabled, default: false, null: false, comment: '是否启用任务提醒'
      t.time :reminder_time, default: '09:00', null: false, comment: '提醒时间（HH:mm格式）'
      t.timestamps
    end

    add_index :task_reminders, [:project_id], unique: true
  end
end

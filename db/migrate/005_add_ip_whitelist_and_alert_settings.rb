# 添加IP白名单和告警设置字段到webhook_configs表
class AddIpWhitelistAndAlertSettings < ActiveRecord::Migration[5.2]
  def up
    # IP白名单字段 - 存储允许执行定时任务的IP地址列表（YAML序列化数组）
    add_column :webhook_configs, :task_reminder_ip_whitelist, :text unless column_exists?(:webhook_configs, :task_reminder_ip_whitelist)
    
    # 告警通知URL - 用于发送告警消息
    add_column :webhook_configs, :alert_webhook_url, :string unless column_exists?(:webhook_configs, :alert_webhook_url)
    
    # 告警通知密钥（用于签名）
    add_column :webhook_configs, :alert_secret_token, :string unless column_exists?(:webhook_configs, :alert_secret_token)
    
    # 是否启用告警通知
    add_column :webhook_configs, :alert_enabled, :boolean, default: false unless column_exists?(:webhook_configs, :alert_enabled)
  end

  def down
    remove_column :webhook_configs, :task_reminder_ip_whitelist if column_exists?(:webhook_configs, :task_reminder_ip_whitelist)
    remove_column :webhook_configs, :alert_webhook_url if column_exists?(:webhook_configs, :alert_webhook_url)
    remove_column :webhook_configs, :alert_secret_token if column_exists?(:webhook_configs, :alert_secret_token)
    remove_column :webhook_configs, :alert_enabled if column_exists?(:webhook_configs, :alert_enabled)
  end
end

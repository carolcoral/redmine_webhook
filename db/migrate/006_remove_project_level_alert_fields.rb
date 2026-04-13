# 移除项目级别的告警字段（告警配置已移至插件管理）
class RemoveProjectLevelAlertFields < ActiveRecord::Migration[5.2]
  def up
    remove_column :webhook_configs, :alert_webhook_url if column_exists?(:webhook_configs, :alert_webhook_url)
    remove_column :webhook_configs, :alert_secret_token if column_exists?(:webhook_configs, :alert_secret_token)
    remove_column :webhook_configs, :alert_enabled if column_exists?(:webhook_configs, :alert_enabled)
  end

  def down
    add_column :webhook_configs, :alert_webhook_url, :string unless column_exists?(:webhook_configs, :alert_webhook_url)
    add_column :webhook_configs, :alert_secret_token, :string unless column_exists?(:webhook_configs, :alert_secret_token)
    add_column :webhook_configs, :alert_enabled, :boolean, default: false unless column_exists?(:webhook_configs, :alert_enabled)
  end
end

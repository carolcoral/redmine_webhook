class WebhookPluginSettingsController < ApplicationController
  before_action :require_admin

  def index
    @settings = load_plugin_settings
  end

  def update
    settings = {
      alert_enabled: params[:webhook_plugin_settings][:alert_enabled].to_i == 1,
      alert_webhook_url: params[:webhook_plugin_settings][:alert_webhook_url].to_s.strip,
      alert_secret_token: params[:webhook_plugin_settings][:alert_secret_token].to_s.strip
    }

    if Setting.plugin_redmine_webhook=(settings)
      flash[:notice] = l(:notice_successful_update)
      redirect_to webhook_plugin_settings_path
    else
      @settings = settings
      render :index
    end
  end

  private

  def load_plugin_settings
    settings = Setting.plugin_redmine_webhook || {}
    {
      alert_enabled: settings[:alert_enabled] || false,
      alert_webhook_url: settings[:alert_webhook_url] || '',
      alert_secret_token: settings[:alert_secret_token] || ''
    }
  end

  def require_admin
    unless User.current.admin?
      render_403
      return false
    end
  end
end

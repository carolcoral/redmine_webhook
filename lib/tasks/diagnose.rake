namespace :webhook do
  desc '诊断多容器部署配置'
  task diagnose: :environment do
    script_path = Rails.root.join('plugins', 'redmine_webhook', 'scripts', 'diagnose_container.rb.bak')
    if File.exist?(script_path)
      load script_path
    else
      puts "错误：诊断脚本不存在：#{script_path}"
    end
  end
end

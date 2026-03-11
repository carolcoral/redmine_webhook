namespace :webhook do
  desc '诊断多容器部署配置'
  task diagnose: :environment do
    load Rails.root.join('plugins', 'redmine_webhook', 'lib', 'tasks', 'diagnose_container.rb')
  end
end

# 任务提醒功能部署指南

## 前置条件

- Redmine 6.1.1+
- Ruby 2.7+
- 数据库权限（PostgreSQL / MySQL / SQLite）

## 部署步骤

### 1. 备份数据库（强烈推荐）

```bash
# PostgreSQL
pg_dump -U redmine redmine > backup_$(date +%Y%m%d).sql

# MySQL
mysqldump -u redmine -p redmine > backup_$(date +%Y%m%d).sql
```

### 2. 更新插件代码

```bash
cd /path/to/redmine/plugins/redmine_webhook
git pull origin master
```

### 3. 安装依赖

```bash
cd /path/to/redmine
bundle install
```

### 4. 运行数据库迁移

```bash
# 开发环境
bundle exec rake redmine:plugins:migrate RAILS_ENV=development

# 生产环境
bundle exec rake redmine:plugins:migrate RAILS_ENV=production
```

**重要：** 迁移完成后，新的表结构才会生效：
- `task_reminders` - 任务提醒配置表
- `holiday_cache` - 节假日缓存表

### 5. 清理缓存

```bash
# 开发环境
bundle exec rake tmp:cache:clear RAILS_ENV=development

# 生产环境
bundle exec rake tmp:cache:clear RAILS_ENV=production
```

### 6. 重启Redmine

```bash
# 如果使用Passenger
touch tmp/restart.txt

# 或者重启服务
sudo service redmine restart
```

### 7. 验证安装

#### 检查定时器是否启动

```bash
tail -f log/production.log | grep "TaskReminderScheduler"
```

应该看到：
```
[WebhookPlugin] Task reminder scheduler started
```

#### 检查数据库表

```bash
rails console
ActiveRecord::Base.connection.tables
# 应该包含 'task_reminders' 和 'holiday_cache'
```

#### 访问设置页面

访问：`http://your-redmine-url/projects/your-project/webhook_settings`

应该能看到任务提醒设置区域（黄色提示框表示需要迁移，迁移后会显示完整设置界面）

### 8. 配置自定义字段（可选但推荐）

#### 创建"手机号"字段

1. 管理后台 → 自定义字段 → 新建
2. 配置：
   - 类型：用户
   - 名称：手机号
   - 格式化：文本框
   - 启用：☑️ 用户

#### 创建"工作状态"字段

1. 管理后台 → 自定义字段 → 新建
2. 配置：
   - 类型：用户
   - 名称：工作状态
   - 格式化：列表
   - 可能的值：在岗、休假、离岗、请假
   - 启用：☑️ 用户

### 9. 获取节假日数据（可选，首次使用会自动获取）

```bash
# 获取当前年份
bundle exec rake task_reminder:fetch_holidays RAILS_ENV=production

# 获取指定年份
bundle exec rake task_reminder:fetch_holidays YEAR=2026 RAILS_ENV=production
```

### 10. 配置任务提醒

1. 进入项目设置 → Webhook菜单
2. 在"任务提醒"部分：
   - ✅ 勾选"启用任务提醒"
   - ⏰ 设置提醒时间（默认09:00）
   - 🌍 选择时区（默认与Redmine一致）
   - 📝 编辑提醒模板
3. 点击"保存"

## 验证功能

### 手动测试

```bash
# 查看当前配置
bundle exec rake task_reminder:show_configs RAILS_ENV=production

# 测试指定项目
bundle exec rake task_reminder:test PROJECT_ID=123 RAILS_ENV=production
```

### 查看日志

```bash
# 查看任务提醒日志
tail -f log/production.log | grep TaskReminder

# 查看分布式锁日志
tail -f log/production.log | grep TaskReminderLock
```

## 分布式部署注意事项

### 配置共享缓存

**生产环境（Redis推荐）：**

```ruby
# config/environments/production.rb
config.cache_store = :redis_cache_store, {
  url: ENV['REDIS_URL'] || 'redis://localhost:6379/0',
  expires_in: 90.days
}
```

**或者使用Memcached：**

```ruby
# config/environments/production.rb
config.cache_store = :mem_cache_store,
  'cache-1.example.com',
  'cache-2.example.com',
  { expires_in: 90.days }
```

### 验证分布式锁

```ruby
rails console
# 创建锁
Rails.cache.write('test_lock', {timestamp: Time.now.to_i, hostname: 'test'}, expires_in: 5.minutes)
# 读取锁
Rails.cache.read('test_lock')
# 删除锁
Rails.cache.delete('test_lock')
```

## 常见问题

### Q1: 迁移失败

**问题：**
```
ActiveRecord::PendingMigrationError
```

**解决：**
```bash
# 检查待处理的迁移
bundle exec rake db:migrate:status RAILS_ENV=production

# 强制重新运行迁移
bundle exec rake redmine:plugins:migrate VERSION=0 RAILS_ENV=production
bundle exec rake redmine:plugins:migrate RAILS_ENV=production
```

### Q2: 定时器没有启动

**问题：** 看不到日志输出

**解决：**
1. 检查插件是否正确安装
2. 检查是否有加载错误：
   ```bash
   grep -i "error\|exception" log/production.log
   ```
3. 重启Redmine

### Q3: 设置页面报错

**问题：**
```
NoMethodError (undefined method 'timezone' for an instance of TaskReminder)
```

**解决：**
数据库迁移未完成，运行：
```bash
bundle exec rake redmine:plugins:migrate RAILS_ENV=production
```

### Q4: 节假日数据获取失败

**问题：**
```
[TaskReminder] Failed to fetch holiday data
```

**解决：**
1. 检查网络连接
2. 检查是否能访问 `unpkg.com`
3. 手动获取数据：
   ```bash
   curl https://unpkg.com/holiday-calendar@1.3.0/data/CN/2026.json
   ```

### Q5: 分布式环境下重复发送

**问题：** 多个服务器同时发送提醒

**解决：**
1. 检查Rails.cache配置
2. 确保所有服务器使用同一个缓存后端
3. 查看锁状态：
   ```ruby
   rails console
   Rails.cache.read('task_reminder:lock:1')
   ```

## 回滚步骤

如果需要回滚：

```bash
# 1. 回滚数据库迁移
cd /path/to/redmine
bundle exec rake redmine:plugins:migrate VERSION=0 NAME=redmine_webhook RAILS_ENV=production

# 2. 恢复代码
cd plugins/redmine_webhook
git checkout previous_version

# 3. 重启Redmine
touch tmp/restart.txt
```

## 监控建议

### 日志监控

```bash
# 持续监控任务提醒
tail -f log/production.log | grep TaskReminder
```

### 性能监控

```ruby
# 查看锁的状态
Rails.cache.read('task_reminder:lock:*')

# 查看节假日缓存
HolidayCache.count
HolidayCache.order(:date).last
```

## 升级路径

从旧版本升级：

```bash
# 1. 备份
pg_dump redmine > backup_before_upgrade.sql

# 2. 更新代码
cd plugins/redmine_webhook
git pull origin master

# 3. 安装依赖
cd ../..
bundle install

# 4. 运行迁移
bundle exec rake redmine:plugins:migrate RAILS_ENV=production

# 5. 清理缓存
bundle exec rake tmp:cache:clear RAILS_ENV=production

# 6. 重启
touch tmp/restart.txt
```

## 支持与帮助

- 📖 [详细使用指南](TASK_REMINDER_GUIDE.md)
- 🐛 [问题反馈](https://github.com/carolcoral/redmine_webhook/issues)
- 📧 [联系作者](https://github.com/carolcoral)

## 注意事项

1. ⚠️ 部署前务必备份数据库
2. ⚠️ 建议在测试环境先验证
3. ⚠️ 确保服务器时间准确（NTP同步）
4. ⚠️ 分布式部署需要配置共享缓存
5. ⚠️ 节假日API依赖外网连接
6. ⚠️ 定时器精度为分钟级别

部署完成后，任务提醒功能将自动开始工作！

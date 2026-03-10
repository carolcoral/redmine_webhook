# 任务提醒功能使用指南

## 功能概述

任务提醒功能会在每日设定的时间，自动检测项目中没有分配任务的成员，并通过钉钉机器人发送提醒消息。

## 快速开始

### 1. 安装依赖

```bash
cd /path/to/redmine
bundle install
```

### 2. 运行数据库迁移

```bash
bundle exec rake redmine:plugins:migrate RAILS_ENV=production
```

### 3. 重启Redmine

```bash
touch tmp/restart.txt
# 或重启你的Redmine服务
```

### 4. 配置自定义字段（可选但推荐）

#### 创建"手机号"字段（用于@提醒）
1. 进入：管理 → 自定义字段 → 新建
2. 配置如下：
   - 类型：用户
   - 名称：手机号
   - 格式化：文本框
   - 启用：☑️ 用户

#### 创建"工作状态"字段（用于识别休假用户）
1. 进入：管理 → 自定义字段 → 新建
2. 配置如下：
   - 类型：用户
   - 名称：工作状态
   - 格式化：列表
   - 可能的值：在岗, 休假, 离岗
   - 启用：☑️ 用户

### 5. 配置任务提醒

1. 进入项目设置 → Webhook菜单
2. 在"任务提醒"部分：
   - ✅ 勾选"启用任务提醒"
   - ⏰ 设置提醒时间（默认09:00）
   - 🌍 选择时区（默认与Redmine一致）
   - 📝 编辑提醒模板（使用默认模板即可）
3. 点击"保存"

### 6. 填写用户信息

进入：管理 → 用户 → 编辑用户

- 在"手机号"字段中填写钉钉绑定的手机号
- 在"工作状态"字段中选择当前状态

### 7. 测试功能

```bash
# 查看当前配置
bundle exec rake task_reminder:show_configs RAILS_ENV=production

# 手动执行提醒检查
bundle exec rake task_reminder:check RAILS_ENV=production

# 测试指定项目
bundle exec rake task_reminder:test PROJECT_ID=123 RAILS_ENV=production
```

## 提醒规则

### 发送条件
- 任务提醒功能已启用
- 当前时间与配置的提醒时间一致（分钟级别）
- 当前日期为工作日（非周末、非节假日）
- 项目中有Webhook配置且已启用

### 用户筛选
- 只检测项目中的激活成员
- 排除"工作状态"为"休假"、"离岗"、"请假"的用户
- 排除有未关闭任务的用户
- **提醒的用户：**
  - 没有任何被指派任务的成员
  - 所有被指派的任务都已关闭的成员

### 节假日处理
- 自动识别周末（周六、周日）
- 自动识别法定节假日（从在线API获取）
- 自动识别调休工作日（即使为周末也需要提醒）
- 节假日数据自动缓存30天

## 提醒模板

### 可用占位符

| 变量 | 说明 | 示例 |
|------|------|------|
| `${project}` | 项目名称 | 网站开发项目 |
| `${user_list}` | 无任务用户列表 | @13800138000 @13800138001 |
| `${date}` | 当前日期 | 2026-01-15 |
| `${count}` | 无任务用户数量 | 3 |

### 默认模板

```
${project} - 无任务提醒

以下成员今日未分配任务：
${user_list}

请及时分配任务。
```

### Markdown模板示例

```markdown
## 🔔 ${project} - 任务提醒

**日期**：${date}
**待分配任务成员**：${count}人

${user_list}

请及时为以上成员分配任务，确保项目进度。
```

## 分布式部署

### 工作原理

在多服务器部署环境下，使用分布式锁确保同一个项目的提醒消息只发送一次，避免重复。

### 分布式锁机制

- 基于 Rails.cache 实现
- 锁键格式：`task_reminder:lock:project_id`
- 锁超时时间：5分钟
- 自动记录锁持有者信息（主机名、进程ID）

### 配置要求

确保 Rails.cache 配置正确：

**生产环境示例（Redis）：**
```ruby
# config/environments/production.rb
config.cache_store = :redis_cache_store, {
  url: ENV['REDIS_URL'],
  expires_in: 90.days
}
```

**开发环境示例（MemoryStore）：**
```ruby
# config/environments/development.rb
config.cache_store = :memory_store
```

### 查看锁状态

```bash
# 在Rails控制台中
Rails.cache.read('task_reminder:lock:1')
# => {"timestamp"=>1642233600, "hostname"=>"web1", "pid"=>12345}
```

## Rake命令详解

### 查看配置

```bash
bundle exec rake task_reminder:show_configs RAILS_ENV=production
```

输出示例：
```
============================================================
任务提醒配置列表
============================================================

项目ID: 1
项目名称: 网站开发项目
启用状态: 是
提醒时间: 09:00
时区: Asia/Shanghai
----------------------------------------

总计: 1 个配置
============================================================
```

### 手动执行提醒检查

```bash
bundle exec rake task_reminder:check RAILS_ENV=production
```

### 获取节假日数据

```bash
# 获取当前年份
bundle exec rake task_reminder:fetch_holidays RAILS_ENV=production

# 指定年份
bundle exec rake task_reminder:fetch_holidays YEAR=2026 RAILS_ENV=production
```

### 清理过期缓存

```bash
bundle exec rake task_reminder:cleanup_cache RAILS_ENV=production
```

### 测试提醒

```bash
bundle exec rake task_reminder:test PROJECT_ID=123 RAILS_ENV=production
```

## 日志查看

所有任务提醒相关操作都会记录到日志中，使用 `[TaskReminder]` 前缀：

```bash
# 查看任务提醒日志
tail -f log/production.log | grep TaskReminder

# 查看定时器日志
tail -f log/production.log | grep TaskReminderScheduler

# 查看分布式锁日志
tail -f log/production.log | grep TaskReminderLock
```

## 常见问题

### Q1: 定时器没有启动？

检查日志中是否有以下信息：
```
[WebhookPlugin] Task reminder scheduler started
```

如果没有，检查：
1. 插件是否正确安装
2. Redmine是否重启
3. 是否有权限启动定时器

### Q2: 没有收到提醒？

检查清单：
1. ✅ 任务提醒是否启用
2. ✅ Webhook是否配置且启用
3. ✅ 当前时间是否为配置的提醒时间
4. ✅ 今天是否为工作日
5. ✅ 查看日志：`log/production.log`（搜索`[TaskReminder]`）

### Q3: 重复收到提醒？

可能原因：
1. 多个服务器实例在运行
2. 分布式锁配置不正确
3. Rails.cache 配置有问题

解决方案：
- 检查 Rails.cache 配置
- 确保所有服务器使用同一个缓存后端
- 查看锁状态：`Rails.cache.read('task_reminder:lock:XXX')`

### Q4: 节假日识别不准确？

解决方法：
```bash
# 手动刷新节假日数据
bundle exec rake task_reminder:fetch_holidays RAILS_ENV=production

# 查看缓存的节假日数据
rails console
HolidayCache.where(year: 2026).order(:date)
```

### Q5: @提醒不生效？

检查清单：
1. ✅ 是否创建了"手机号"自定义字段
2. ✅ 用户是否填写了手机号
3. ✅ 手机号是否与钉钉绑定账号一致
4. ✅ Webhook配置是否正确

### Q6: 如何完全禁用任务提醒？

方法1：在所有项目中取消勾选"启用任务提醒"
方法2：停止定时器（需要修改代码）

## 性能优化建议

1. **节假日缓存**：节假日数据会缓存30天，避免频繁请求API
2. **数据库索引**：已为相关字段添加索引，确保查询性能
3. **批量操作**：使用`find_each`处理大量项目
4. **定时器频率**：每分钟检查一次，可根据需要调整

## 注意事项

1. ⚠️ 确保服务器时间准确（NTP同步）
2. ⚠️ 时区配置必须与Redmine配置一致
3. ⚠️ 分布式部署环境需要配置共享缓存（如Redis）
4. ⚠️ 节假日API依赖外网，需确保网络连接
5. ⚠️ 定时器在Redmine重启后自动启动，无需手动干预

## 技术支持

如有问题，请访问：
- 📖 [项目主页](https://github.com/carolcoral/redmine_webhook)
- 🐛 [问题反馈](https://github.com/carolcoral/redmine_webhook/issues)
- 📧 [联系作者](https://github.com/carolcoral)

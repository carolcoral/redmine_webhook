# 任务提醒功能检查报告

## 功能概述

本报告描述了redmine_webhook插件中任务提醒功能的完整实现。

## 已实现的功能

### 1. 定时任务检查
- **文件**: `/workspace/config/initializers/task_reminder_scheduler.rb`
- **功能**: 每分钟执行一次任务提醒检查
- **调度器**: Rufus::Scheduler
- **Cron表达式**: `* * * * *` (每分钟)
- **环境**: production 和 development

### 2. 时间匹配机制
- **文件**: `/workspace/app/services/task_reminder_service.rb`
- **方法**: `check_and_send_reminders`
- **功能**: 只处理提醒时间与当前时间匹配的项目
- **时间格式**: HH:mm (如 15:30)

### 3. 分布式锁机制
- **实现**: 基于Rails缓存
- **锁键格式**: `task_reminder_lock_project_<project_id>_<YYYY-MM-DD>_<HH:mm>`
- **锁过期时间**: 300秒 (5分钟)
- **隔离级别**: 项目级别 (每个项目独立锁)

### 4. 节假日检查
- **文件**: `/workspace/app/services/holiday_service.rb`
- **功能**: 跳过节假日的提醒
- **数据源**: unpkg.com/holiday-calendar
- **缓存**: 30天

### 5. 成员筛选
- **条件**: 工作状态为"在岗"
- **自定义字段**: UserCustomField - "工作状态"
- **字段值**: "在岗"

### 6. 任务筛选
- **排除状态**: "已关闭"
- **条件**: 没有非"已关闭"状态的任务才需要提醒

### 7. 批量提醒
- **方法**: `send_batch_reminder`
- **功能**: 一次性发送所有需要提醒的用户
- **消息格式**: 固定的提醒语句 + 用户列表

### 8. 钉钉通知
- **方法**: `send_to_dingtalk`
- **功能**: 通过钉钉机器人发送消息
- **@提醒**: 支持手机号批量@提醒
- **签名**: 支持钉钉签名验证

## 消息格式

```
⚠️ 任务提醒

以下成员当前没有指派给他们的待办任务，请及时分配任务：

@13800138000 (张三)
@13800138001 (李四)
@赵六

项目：网站开发项目
```

## 功能流程

### 检查流程

```
定时任务触发 (每分钟)
    ↓
获取当前时间 (HH:mm)
    ↓
查询启用提醒的项目
    ↓
筛选时间匹配的项目
    ↓
对每个项目:
    - 获取分布式锁
    - 检查节假日
    - 筛选在岗成员
    - 检查每个用户的任务状态
    - 收集需要提醒的用户
    - 批量发送钉钉提醒
    - 释放锁
```

### 日志示例

```
[TaskReminder] ========== Task Reminder Check Started at 2026-03-09 15:30:00 ==========
[TaskReminder] Current time (HH:mm): 15:30
[TaskReminder] Current date (YYYY-MM-DD): 2026-03-09
[TaskReminder] Found 3 projects with reminders enabled
[TaskReminder] Found 1 projects with reminder time matching current time (15:30)
[TaskReminder] - Project: 网站开发项目 (ID: 1), Reminder Time: 15:30
[TaskReminder] Attempting to acquire distributed lock for project 网站开发项目: task_reminder_lock_project_1_2026-03-09_15:30
[TaskReminder] Distributed lock acquired for project 网站开发项目
[TaskReminder] ========== Checking Project: 网站开发项目 (ID: 1) ==========
[TaskReminder] Today: 2026-03-09 (Monday)
[TaskReminder] Date 2026-03-09 is a workday, proceeding with reminder check for project 网站开发项目
[TaskReminder] Found 3 active members in project 网站开发项目
[TaskReminder] Active members: 张三, 李四, 王五
[TaskReminder] Starting to check each member for tasks...
[TaskReminder] Checking user: 张三 (ID: 1)
[TaskReminder] ✅ User 张三 has NO active tasks - WILL REMIND
[TaskReminder] Checking user: 李四 (ID: 2)
[TaskReminder] ⏭️ User 李四 has 2 active task(s), skipping reminder
[TaskReminder] Checking user: 王五 (ID: 3)
[TaskReminder] ✅ User 王五 has NO active tasks - WILL REMIND
[TaskReminder] Total users to remind: 2
[TaskReminder] Users with phone info: 张三(13800138000), 王五()
[TaskReminder] Sending batch reminder to 2 users
[TaskReminder] Webhook enabled for project 网站开发项目
[TaskReminder] Batch reminder message built: ⚠️ 任务提醒...
[TaskReminder] Phones for @mention: 13800138000
[TaskReminder] @Mention info: {:isAtAll=>false, :atMobiles=>["13800138000"], ...}
[TaskReminder] Sending message to DingTalk...
[TaskReminder] Webhook URL: https://oapi.dingtalk.com/robot/send?...
[TaskReminder] Secret token: Yes
[TaskReminder] ✅ DingTalk message sent successfully (HTTP 200)
[TaskReminder] ✅ Batch reminder sent to 2 users
[TaskReminder] ========== Project 网站开发项目 check completed ==========
[TaskReminder] ========== Task Reminder Check Completed ==========
[TaskReminder] Distributed lock released: task_reminder_lock_project_1_2026-03-09_15:30
```

## 配置要求

### Redmine配置
1. **任务提醒设置页面**:
   - 路径: 项目设置 → Webhook设置
   - 配置项:
     - 启用任务提醒 (复选框)
     - 提醒时间 (时间选择器: HH:mm)
     - 时间范围: 00:00 - 23:59

2. **Webhook设置**:
   - Webhook地址 (必填)
   - 密钥令牌 (可选)
   - 启用状态 (复选框)
   - 状态模板

3. **自定义字段**:
   - "工作状态" (UserCustomField)
   - "手机号" (UserCustomField)

### 数据库表
1. **task_reminders**:
   - project_id (外键，唯一)
   - enabled (布尔值)
   - reminder_time (time类型)

2. **webhook_configs**:
   - project_id (外键，唯一)
   - enabled (布尔值)
   - webhook_url (字符串)
   - secret_token (字符串)
   - status_templates (序列化)
   - enabled_statuses (序列化)

## 验证检查清单

### 1. 定时任务
- [x] Rufus::Scheduler已配置
- [x] 每分钟执行一次
- [x] 调用TaskReminderService.check_and_send_reminders

### 2. 时间匹配
- [x] 只处理时间匹配的项目
- [x] 使用HH:mm格式比较
- [x] 当前时间日志输出

### 3. 分布式锁
- [x] 使用Rails.cache实现
- [x] 锁键包含项目ID
- [x] 锁有过期时间
- [x] 确保释放锁

### 4. 节假日检查
- [x] 调用HolidayService.should_remind?
- [x] 跳过节假日

### 5. 成员筛选
- [x] 查询"工作状态"自定义字段
- [x] 筛选"在岗"成员
- [x] 输出成员数量

### 6. 任务检查
- [x] 查询"已关闭"状态
- [x] 排除已关闭的任务
- [x] 输出任务数量

### 7. 钉钉通知
- [x] 构建批量消息
- [x] 收集手机号
- [x] 使用atMobiles批量@
- [x] 发送HTTP POST请求
- [x] 处理签名验证
- [x] 记录响应状态

## 潜在问题和排查

### 问题1: 没有看到执行日志
**可能原因**:
1. 定时任务未启动
2. 当前时间不匹配任何项目的提醒时间
3. 所有项目的任务提醒未启用

**排查步骤**:
1. 检查Rails日志中是否有`[TaskReminder]`前缀的日志
2. 检查数据库中是否有启用的任务提醒配置
3. 验证当前系统时间
4. 手动执行TaskReminderService.check_and_send_reminders测试

### 问题2: 提醒未发送
**可能原因**:
1. Webhook未启用
2. Webhook地址不正确
3. 钉钉机器人配置错误
4. 网络连接问题
5. 分布式锁获取失败

**排查步骤**:
1. 检查日志中是否有错误信息
2. 验证Webhook配置
3. 测试钉钉机器人webhook
4. 检查网络连接
5. 查看钉钉消息发送记录

### 问题3: 提醒时间不正确
**可能原因**:
1. 时区配置不正确
2. 数据库存储的时间与预期不符
3. 前端输入格式验证问题

**排查步骤**:
1. 检查Rails时区配置
2. 检查PostgreSQL时区
3. 验证保存到数据库的值
4. 检查前端显示的值

## 测试建议

### 手动触发测试
在Rails console中执行:

```ruby
# 执行任务提醒检查
TaskReminderService.check_and_send_reminders
```

### 查看配置
```ruby
# 查看所有启用的任务提醒
TaskReminder.where(enabled: true)

# 查看特定项目的配置
TaskReminder.for_project(Project.find(1))

# 查看所有Webhook配置
WebhookConfig.all
```

### 测试钉钉webhook
```bash
# 测试webhook是否可用
curl -X POST 'https://oapi.dingtalk.com/robot/send?access_token=YOUR_TOKEN' \
  -H 'Content-Type: application/json' \
  -d '{"msgtype":"text","text":{"content":"测试消息"}}'
```

## 总结

任务提醒功能已完整实现，包括:
- ✅ 定时任务检查
- ✅ 时间匹配机制
- ✅ 分布式锁支持
- ✅ 节假日过滤
- ✅ 成员筛选
- ✅ 任务状态检查
- ✅ 批量提醒发送
- ✅ 钉钉@提醒
- ✅ 详细的日志输出
- ✅ 错误处理

如果问题仍然存在，请参考本文档中的排查步骤进行诊断。

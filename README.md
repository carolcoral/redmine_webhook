# Redmine Webhook Plugin 🚀

[![Redmine](https://img.shields.io/badge/Redmine-6.1%2B-blue)](https://www.redmine.org/)
[![Ruby](https://img.shields.io/badge/Ruby-2.7%2B-red)](https://www.ruby-lang.org/)
[![License](https://img.shields.io/badge/License-MIT-green)](LICENSE)
[![Version](https://img.shields.io/badge/Version-1.1.0-orange)](CHANGELOG.md)

Redmine webhook通知插件，支持钉钉自定义机器人消息通知，实现项目任务状态变更的实时通知和定时任务提醒。

## ✨ 核心特性

### Webhook 通知
- **智能@提醒**：自动@任务指派人，支持手机号强提醒
- **子项目同步**：一键同步配置到所有子项目
- **富文本模板**：支持Markdown和HTML格式
- **状态多选**：自由选择触发通知的状态
- **钉钉签名验证**：支持机器人安全设置

### 任务提醒（v1.1.0新增）
- **定时提醒**：每日定时提醒无任务成员
- **智能排除**：自动排除休假用户和已关闭任务
- **节假日识别**：自动识别周末和节假日，智能跳过
- **分布式支持**：支持多服务器部署环境
- **自定义模板**：支持自定义提醒消息模板

## 🚀 快速开始（3分钟上手）

### 1. 安装插件

```bash
cd /path/to/redmine/plugins
git clone https://github.com/carolcoral/redmine_webhook.git redmine_webhook
cd /path/to/redmine
bundle install
bundle exec rake redmine:plugins:migrate RAILS_ENV=production
```

### 2. 重启Redmine

```bash
touch tmp/restart.txt  # 或重启你的Redmine服务
```

### 3. 配置钉钉机器人

1. 钉钉群 → 群设置 → 智能群助手 → 添加机器人 → 自定义
2. 复制Webhook URL：`https://oapi.dingtalk.com/robot/send?access_token=xxx`
3. （可选）启用签名验证并复制密钥

### 4. 配置插件

进入项目 → Webhook菜单：

- ✅ **启用Webhook**：勾选
- 🔗 **Webhook地址**：粘贴钉钉URL
- 🔑 **密钥令牌**：粘贴签名密钥（如启用）
- 📝 **通知模板**：使用示例模板

**示例模板：**
```
${user} 更新了任务 "${task}"
状态：${status}
项目：${project}

查看详情：${url}
```

### 5. 配置任务提醒（v1.1.0新增）

进入项目 → Webhook菜单 → 任务提醒设置：

- ✅ **启用任务提醒**：勾选
- ⏰ **提醒时间**：设置每日提醒时间（默认早上9点）
- 🌍 **时区**：选择项目所在时区
- 📝 **提醒模板**：自定义提醒消息

**默认提醒模板：**
```
${project} - 任务提醒

以下成员没有待处理任务（无任务或所有任务已关闭）：
${user_list}

请及时分配新任务。
```

**提醒逻辑：**
- 检查项目中所有激活成员
- 排除休假状态的用户
- 排除有未关闭任务的用户
- **提醒的用户：**
  - 没有任何被指派任务的成员
  - 所有被指派的任务都已关闭的成员
- 周末及节假日自动跳过
- 支持通过手机号@提醒

### 6. 测试通知

**Webhook通知：**
1. 创建或更新任务
2. 变更到已配置的状态
3. 查看钉钉是否收到通知

**任务提醒测试：**
```bash
# 查看当前配置
bundle exec rake task_reminder:show_configs RAILS_ENV=production

# 手动执行提醒检查
bundle exec rake task_reminder:check RAILS_ENV=production

# 测试指定项目的提醒
bundle exec rake task_reminder:test PROJECT_ID=123 RAILS_ENV=production
```

> 💡 **提示**：首次使用建议先创建测试任务验证

## 📝 通知模板

### 占位符变量

| 变量 | 说明 | 示例 |
|------|------|------|
| `${user}` | 操作用户 | 张三 |
| `${task}` | 任务标题 | 修复登录bug |
| `${status}` | 当前状态 | 进行中 |
| `${project}` | 项目名称 | 网站开发 |
| `${url}` | 任务链接 | http://redmine.example.com/issues/123 |
| `${notes}` | 备注信息 | 已修复验证问题 |
| `${priority}` | 优先级 | 紧急 |
| `${tracker}` | 跟踪类型 | Bug |
| `${assigned_to}` | 指派人 | 李四 |

### 模板示例

**基础模板：**
```
${user} 更新了任务 "${task}"
状态：${status}
项目：${project}

查看详情：${url}
```

**Markdown模板：**
```markdown
## 📋 ${project} - 任务更新

**任务：** ${task}
**状态：** ${status}
**操作人：** ${user}
**指派人：** ${assigned_to}

[查看详情](${url})
```

> 🔍 **格式说明**：系统会根据模板内容自动检测使用Markdown还是纯文本

## 🔔 智能@提醒（v1.0.3）

在模板中使用`${assigned_to}`变量，自动@任务指派人。

### ⚡ 快速配置

**步骤 1：创建自定义字段**

管理 → 自定义字段 → 新建：
- 类型：**用户**
- 名称：**手机号**（必须精确匹配）
- 启用：**☑️ 用户**

**步骤 2：填写手机号**

管理 → 用户 → 编辑用户 → 手机号字段 → 填写钉钉绑定手机号

**步骤 3：在模板中使用**

```
${user} 更新了任务 "${task}"
指派人：${assigned_to}
```

### ✅ 效果

| 状态 | 效果 |
|-----|------|
| 有手机号 | 🚨 **强提醒**（弹窗+红色标记） |
| 无手机号 | 💬 仅显示@昵称 |

### ⚠️ 重要规则

- **必须**在模板中使用`${assigned_to}`才会触发@功能
- 纯文本格式使用`atMobiles`参数（强提醒）
- Markdown格式@信息嵌入文本（效果有限）

## 🔄 子项目同步（v1.0.3）

一键将配置同步到所有子项目。

### 使用方法

1. 在webhook配置页面，找到"同步配置到子项目"
2. 选择需要同步的子项目
3. 点击保存

### 智能特性

- ✅ **自动检测模块**：未启用webhook模块的子项目自动跳过
- ✅ **智能冲突处理**：已存在配置时更新，不存在时创建
- ✅ **事务保护**：使用数据库事务确保一致性
- ✅ **统计反馈**：显示同步结果

## 🔔 任务提醒（v1.1.0）

### 功能特点

- **定时提醒**：每日定时提醒项目中无任务的成员
- **智能过滤**：自动排除休假用户和有任务的成员
- **节假日识别**：自动识别周末和法定节假日
- **分布式支持**：支持多服务器部署环境
- **@提醒功能**：支持通过手机号进行@提醒

### 配置步骤

1. 在项目Webhook设置中启用"任务提醒"
2. 设置提醒时间（小时和分钟）
3. 选择项目时区
4. 自定义提醒消息模板

### 占位符变量

| 变量 | 说明 | 示例 |
|------|------|------|
| `${project}` | 项目名称 | 网站开发 |
| `${user_list}` | 需要新任务的成员列表（支持@手机号） | @13800138000 @13800138001 |
| `${date}` | 当前日期 | 2026-01-15 |
| `${count}` | 需要分配任务的成员数量 | 3 |

### 工作流程

1. 定时器每分钟检查一次是否有需要发送的提醒
2. 获取所有启用了任务提醒的项目
3. 对每个项目检查是否到达提醒时间
4. 使用分布式锁确保多服务器环境下只有一个实例执行
5. 查找需要分配任务的成员：
   - 获取项目所有激活成员
   - 排除休假状态的用户
   - 排除有未关闭任务的用户
   - 只提醒：
     - 没有任何被指派任务的成员
     - 所有被指派的任务都已关闭的成员
6. 构建并发送提醒消息到钉钉

### 分布式部署

插件使用分布式锁机制确保多服务器环境下不会重复发送提醒：

- 基于 Rails.cache 实现
- 锁超时时间：5分钟
- 自动记录锁的主机名和进程ID
- 自动清理过期锁

### Rake 命令

```bash
# 查看任务提醒配置
bundle exec rake task_reminder:show_configs RAILS_ENV=production

# 手动执行提醒检查
bundle exec rake task_reminder:check RAILS_ENV=production

# 获取并缓存节假日数据
bundle exec rake task_reminder:fetch_holidays RAILS_ENV=production

# 指定年份获取节假日
bundle exec rake task_reminder:fetch_holidays YEAR=2026 RAILS_ENV=production

# 清理过期的节假日缓存
bundle exec rake task_reminder:cleanup_cache RAILS_ENV=production

# 测试指定项目的提醒
bundle exec rake task_reminder:test PROJECT_ID=123 RAILS_ENV=production
```

### 日志

所有任务提醒相关操作都会记录到日志中，使用 `[TaskReminder]` 前缀过滤：

```bash
tail -f log/production.log | grep TaskReminder
```

## 🐛 常见问题

<details>
<summary>Q1: 配置后收不到通知？</summary>

检查清单：
1. ✅ Webhook是否启用
2. ✅ Webhook URL是否正确
3. ✅ 是否勾选了对应的状态
4. ✅ 查看日志：`log/production.log`（搜索`[Webhook]`）
</details>

<details>
<summary>Q2: @提醒不生效？</summary>

检查清单：
1. ✅ 模板是否包含`${assigned_to}`变量
2. ✅ 是否创建了"手机号"自定义字段
3. ✅ 用户是否填写了手机号
4. ✅ 是否为纯文本格式（Markdown效果有限）
</details>

<details>
<summary>Q3: 子项目同步失败？</summary>

检查清单：
1. ✅ 子项目是否启用了webhook模块
2. ✅ 是否有权限访问子项目
3. ✅ 查看日志中的错误信息
</details>

## 🔗 相关链接

- 📖 [详细更新日志](CHANGELOG.md)
- 🐛 [问题反馈](https://github.com/carolcoral/redmine_webhook/issues)
- ⭐ [项目主页](https://github.com/carolcoral/redmine_webhook)
- 📄 [MIT许可证](LICENSE)

## 📄 许可证

MIT License

## 👤 作者

**carolcoral**

- GitHub: [@carolcoral](https://github.com/carolcoral)
- 项目地址: https://github.com/carolcoral/redmine_webhook

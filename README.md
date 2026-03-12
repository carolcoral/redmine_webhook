# Redmine Webhook Plugin 🚀

[![Redmine](https://img.shields.io/badge/Redmine-6.1%2B-blue)](https://www.redmine.org/)
[![Ruby](https://img.shields.io/badge/Ruby-2.7%2B-red)](https://www.ruby-lang.org/)
[![License](https://img.shields.io/badge/License-MIT-green)](LICENSE)
[![Version](https://img.shields.io/badge/Version-1.0.4-orange)](CHANGELOG.md)

Redmine webhook通知插件，支持钉钉自定义机器人消息通知，实现项目任务状态变更的实时通知。

## ✨ 核心特性

- **任务提醒**：自动每日提醒成员记录工时，支持多容器部署，包含当前项目及所有父子项目
- **智能@提醒**：自动@任务指派人，支持手机号强提醒
- **子项目同步**：一键同步配置到所有子项目
- **富文本模板**：支持Markdown和HTML格式
- **状态多选**：自由选择触发通知的状态
- **钉钉签名验证**：支持机器人安全设置

## 🚀 快速开始

### 安装插件

```bash
cd /path/to/redmine/plugins
git clone https://github.com/carolcoral/redmine_webhook.git redmine_webhook
cd /path/to/redmine
bundle install
bundle exec rake redmine:plugins:migrate RAILS_ENV=production
touch tmp/restart.txt
```

### 配置钉钉机器人

1. 钉钉群 → 群设置 → 智能群助手 → 添加机器人 → 自定义
2. 复制Webhook URL：`https://oapi.dingtalk.com/robot/send?access_token=xxx`
3. （可选）启用签名验证并复制密钥

### 配置插件

进入项目 → Webhook菜单：
- ✅ 启用Webhook
- 🔗 Webhook地址
- 🔑 密钥令牌（签名验证）
- 📝 通知模板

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

## 🔔 智能@提醒

在模板中使用`${assigned_to}`变量，自动@任务指派人。

### 配置步骤

1. 管理 → 自定义字段 → 新建用户字段，名称为"手机号"
2. 管理 → 用户 → 编辑 → 填写手机号
3. 在模板中使用`${assigned_to}`

### 效果

- 有手机号：强提醒（弹窗+红色标记）
- 无手机号：仅显示@昵称

## ⏰ 任务提醒

自动每日提醒项目成员记录工时或更新任务。

### 配置方法

1. 进入项目 → Webhook设置 → 任务提醒
2. 启用任务提醒功能
3. 设置提醒时间（小时：分钟）
4. 自定义提醒消息模板

### 提醒规则

- 智能过滤：仅提醒当天无任务的在岗成员
- 多项目范围：包含当前项目、所有父项目、所有子项目
- 工作状态识别：工作状态为空的成员默认视为在岗
- 多用户提醒：支持@提醒多个相关用户

### 多容器部署

- 自动防重：使用数据库锁防止多容器重复发送
- 智能回退：数据库锁不可用时自动切换到缓存锁
- 无需配置：系统自动使用最佳锁策略

## 🔄 子项目同步

一键将配置同步到所有子项目。

1. 在webhook配置页面，找到"同步配置到子项目"
2. 选择需要同步的子项目
3. 点击保存

## 🔗 相关链接

- 📖 [详细更新日志](CHANGELOG.md)
- 🐛 [问题反馈](https://github.com/carolcoral/redmine_webhook/issues)
- ⭐ [项目主页](https://github.com/carolcoral/redmine_webhook)

## 📄 许可证

MIT License

## 👤 作者

**carolcoral**

- GitHub: [@carolcoral](https://github.com/carolcoral)
- 项目地址: https://github.com/carolcoral/redmine_webhook

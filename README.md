# Redmine Webhook Plugin 🚀

[![Redmine](https://img.shields.io/badge/Redmine-6.1%2B-blue)](https://www.redmine.org/)
[![Ruby](https://img.shields.io/badge/Ruby-2.7%2B-red)](https://www.ruby-lang.org/)
[![License](https://img.shields.io/badge/License-MIT-green)](LICENSE)
[![Version](https://img.shields.io/badge/Version-1.0.3-orange)](CHANGELOG.md)

Redmine webhook通知插件，支持钉钉自定义机器人消息通知，实现项目任务状态变更的实时通知。

## ✨ 核心特性

- **智能@提醒**：自动@任务指派人，支持手机号强提醒（v1.0.3）
- **子项目同步**：一键同步配置到所有子项目（v1.0.3）
- **富文本模板**：支持Markdown和HTML格式
- **状态多选**：自由选择触发通知的状态
- **钉钉签名验证**：支持机器人安全设置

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

### 5. 测试通知

1. 创建或更新任务
2. 变更到已配置的状态
3. 查看钉钉是否收到通知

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

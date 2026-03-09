# 更新日志 (Changelog)

## [1.0.4] - 任务提醒功能

### 🚀 新增功能

#### 任务提醒模块
- 每日自动提醒未分配任务的团队成员
- 支持自定义提醒时间（默认09:00）
- 智能过滤工作状态：仅提醒"在岗"用户，排除"休假"状态
- 任务状态判断：仅统计非DONE状态的任务
- 节假日智能识别：自动跳过法定节假日
- 调休工作日支持：补班日正常发送提醒
- 节假日数据缓存：30天缓存减少API请求
- 项目级别独立配置：每个项目可独立启用和设置提醒时间

### 🔧 技术实现

- 使用Rufus-Scheduler实现定时任务
- 集成holiday-calendar API获取节假日数据
- Rails.cache实现节假日数据缓存
- 独立的Service层封装业务逻辑
- 支持递归查询多级子项目
- 完善的错误处理和日志记录

### 📋 前置要求

需要创建以下自定义字段：
- 工作状态（UserCustomField）：标识用户是否在岗
- 手机号（UserCustomField）：用于钉钉@提醒

### 📝 升级说明

```bash
cd /path/to/redmine
git pull origin master
bundle install
bundle exec rake redmine:plugins:migrate RAILS_ENV=production
bundle exec rake tmp:cache:clear RAILS_ENV=production
# 重启Redmine服务
touch tmp/restart.txt
```

---

## [1.0.3] - 功能增强与优化

### 🚀 新增功能

#### 智能@提醒（DingTalk）
- 基于Redmine自定义字段实现真正的钉钉@提醒功能
- 通过用户手机号实现钉钉强提醒（弹窗+红色标记）
- 自动从`custom_fields`和`custom_values`表读取手机号
- **重要规则**：仅在模板中包含`${assigned_to}`变量时才会触发@功能
- 智能避免重复显示：有手机号时不显示`${assigned_to}`值
- 支持Markdown和纯文本两种消息格式
- 纯文本格式使用`atMobiles`参数实现强提醒
- Markdown格式将@信息嵌入消息内容

#### 子项目同步
- 一键将当前项目webhook配置同步到所有子项目
- 支持多级子项目递归同步（不限层级深度）
- 自动检测子项目是否启用webhook模块
- 智能冲突处理：已存在配置时更新，不存在时创建
- 使用数据库事务确保操作原子性
- 实时显示同步统计结果（创建/更新数量）

### 🔧 修复改进

#### UI/UX优化
- 修复Redmine 6.1+菜单高亮问题
- 使用`setTimeout`延时确保Redmine菜单初始化完成
- 同时监听`DOMContentLoaded`和Turbo/Turbolinks事件
- 分别处理`<a>`标签和父级`<li>`元素的`selected`类
- 优化配置页面视觉设计（渐变背景提示框）
- 改进子项目选择界面（网格布局、批量操作）
- 响应式设计优化，适配不同屏幕尺寸
- 将模板输入框改为文本域，支持多行内容
- 提供所有可用变量的详细说明表格
- 改进占位符文档折叠面板样式

#### 代码质量优化
- 使用IIFE避免JavaScript全局污染
- 添加`use strict`严格模式
- 优化DOM查询和操作性能
- 完善错误处理和日志记录

#### 状态配置持久化改进
- 使用状态名称（name）而非ID作为配置键
- 解决状态顺序变化导致的配置错乱问题
- 使用Rails serialize YAML序列化数组数据
- 完善Strong Parameters数组参数处理

#### 数据库查询优化
- 使用递归CTE查询获取所有子项目
- 兼容PostgreSQL、MySQL、SQLite
- 减少数据库查询次数，提升性能

### 📚 文档完善

- 优化README.md结构（精简50%内容）
- 创建CHANGELOG.md记录版本历史
- 添加详细的@功能配置指南
- 补充故障排查指南和完整示例

### 🐛 修复的Bug

1. 状态配置无法保存（强参数问题）
2. 模板映射使用错误的状态ID
3. 表单提交后状态配置丢失
4. 子项目同步创建重复记录
5. 菜单高亮不生效（Redmine 6.1+）
6. 文本域不支持多行输入
7. ${assigned_to}变量重复显示
8. customized_type查询错误（应为Principal）

### 📈 性能提升

- 子项目查询：从N+1查询优化为1次CTE递归查询
- 模板渲染：减少不必要的字符串操作
- 数据库写入：使用事务批量操作

### 📝 升级说明

```bash
cd /path/to/redmine
git pull origin master
bundle exec rake redmine:plugins:migrate RAILS_ENV=production
bundle exec rake tmp:cache:clear RAILS_ENV=production
# 重启Redmine服务
touch tmp/restart.txt
```

**配置@提醒功能（可选）：**
```bash
# 1. 创建自定义字段
# 管理 → 自定义字段 → 新建
# 类型：用户，名称：手机号

# 2. 填写用户手机号
# 管理 → 用户 → 编辑 → 手机号

# 3. 模板中使用${assigned_to}
```

---

## [1.0.2] - 基础功能完善

### 修复改进
- 修复Redmine 6.1+菜单高亮问题
- 优化子项目同步逻辑，自动检测webhook模块启用状态
- 改进JavaScript代码质量
- 完善错误处理和日志记录

### 新增功能
- 状态配置持久化改进
- 数据库查询优化

### UI/UX优化
- 配置页面视觉优化
- 模板输入体验改进

---

## [1.0.1] - 初始版本

### 新增功能
- 基础Webhook功能
- 钉钉机器人集成
- 任务状态变更通知
- 签名验证支持
- 基础模板变量替换（user, task, status, project, url, notes, priority, tracker）

### 技术特性
- 项目级独立配置
- 支持状态多选控制
- 支持Markdown和富文本模板
- 9个内置占位符自动替换

---

**版本号规则**: 遵循[语义化版本控制](https://semver.org/lang/zh-CN/)

**版本说明**:
- **v1.0.4**: 任务提醒版本 - 新增每日任务提醒功能，智能节假日识别
- **v1.0.3**: 功能增强版本 - 新增@提醒和子项目同步功能，UI/UX全面优化
- **v1.0.2**: 基础完善版本 - 修复bug，优化性能，改进UI
- **v1.0.1**: 初始版本 - 基础webhook功能，支持钉钉通知

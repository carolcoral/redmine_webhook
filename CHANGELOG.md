# 更新日志 (Changelog)

## [1.1.0] - 任务提醒功能

### 🚀 新增功能

#### 任务提醒模块
- 每日定时提醒项目中无任务的成员
- 支持自定义提醒时间（默认早上9点）
- 支持时区同步，自动适配Redmine配置的时区
- 自动识别周末和节假日，智能跳过提醒
- 支持通过钉钉机器人发送提醒消息
- 支持自定义提醒消息模板
- 集成钉钉@提醒功能，支持手机号强提醒

#### 节假日管理
- 自动从在线API获取节假日数据（https://unpkg.com/holiday-calendar）
- 支持法定节假日识别
- 支持调休工作日识别
- 节假日数据自动缓存，有效期30天
- 支持手动刷新节假日数据
- 支持多年度节假日数据管理

#### 分布式部署支持
- 基于Rails.cache实现分布式锁机制
- 确保多服务器环境下只有一个实例发送提醒
- 自动记录锁的持有者信息（主机名、进程ID）
- 锁超时时间5分钟，防止死锁
- 自动清理过期锁

#### 智能用户筛选
- 自动排除休假状态的用户（通过"工作状态"自定义字段）
- 自动排除有未关闭任务的用户
- 提醒的用户：
  - 没有任何被指派任务的成员
  - 所有被指派的任务都已关闭的成员
- 不限制任务的时间范围
- 支持所有激活的项目成员检测
- 同一项目内的所有符合条件的用户合并为一条消息提醒

#### Rake任务
- `task_reminder:check` - 手动执行提醒检查
- `task_reminder:show_configs` - 查看当前任务提醒配置
- `task_reminder:fetch_holidays` - 获取并缓存节假日数据
- `task_reminder:cleanup_cache` - 清理过期的节假日缓存
- `task_reminder:test` - 测试指定项目的提醒功能

### 🔧 技术实现

#### 定时任务调度
- 使用rufus-scheduler实现定时任务
- 每分钟检查一次是否有需要发送的提醒
- 定时器在插件加载时自动启动
- 支持生产环境和开发环境

#### 数据库变更
- 新增`task_reminders`表：存储任务提醒配置
- 新增`holiday_cache`表：缓存节假日数据
- 支持时区配置和时间精确设置

#### 占位符变量
- `${project}` - 项目名称
- `${user_list}` - 无任务用户列表（支持@手机号）
- `${date}` - 当前日期
- `${count}` - 无任务用户数量

### 📚 文档更新
- 更新README.md添加任务提醒使用说明
- 添加Rake任务使用指南
- 补充分布式部署说明
- 添加节假日配置指南

### 📝 升级说明

```bash
cd /path/to/redmine
git pull origin master
bundle install  # 安装rufus-scheduler依赖
bundle exec rake redmine:plugins:migrate RAILS_ENV=production
bundle exec rake tmp:cache:clear RAILS_ENV=production
# 重启Redmine服务
touch tmp/restart.txt

# 获取节假日数据（可选，插件首次使用时会自动获取）
bundle exec rake task_reminder:fetch_holidays RAILS_ENV=production
```

### ⚠️ 注意事项
- 需要创建"手机号"自定义字段以支持@提醒功能
- 需要创建"工作状态"自定义字段以识别休假用户
- 确保Rails.cache配置正确（分布式部署环境）
- 定时器会在Redmine启动时自动启动，无需额外配置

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
- **v1.1.0**: 功能扩展版本 - 新增任务提醒模块，支持定时提醒、节假日识别、分布式部署
- **v1.0.3**: 功能增强版本 - 新增@提醒和子项目同步功能，UI/UX全面优化
- **v1.0.2**: 基础完善版本 - 修复bug，优化性能，改进UI
- **v1.0.1**: 初始版本 - 基础webhook功能，支持钉钉通知

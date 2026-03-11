# 服务启动问题排查

## 当前状态

服务无法启动，但 linter 没有发现语法错误。

## 临时解决方案

已注释掉 init.rb 中的任务提醒初始化代码，让系统先恢复启动。

### 步骤1：检查是否能正常启动

```bash
# 重启服务
docker-compose restart

# 查看日志
docker-compose logs -f <container_name>
```

如果服务能正常启动，说明问题确实出在任务提醒初始化上。

### 步骤2：收集完整错误信息

如果仍然启动失败，请提供：

1. **完整的错误堆栈**
```bash
docker logs <container_name> > error.log
cat error.log
```

2. **具体的错误消息**
错误堆栈应该包含类似这样的内容：
```
<错误类型>: <错误消息>
from <文件位置>
from <更多堆栈>
```

### 步骤3：逐步启用功能

如果服务能正常启动，可以逐步重新启用功能：

#### 方案A：手动创建数据库锁表

```bash
docker exec -i <container_name> rake webhook:create_lock_table RAILS_ENV=production
```

#### 方案B：修改 init.rb 重新启用

取消注释 init.rb 中的任务提醒初始化代码：

```ruby
# 取消注释这部分
Rails.application.config.after_initialize do
  begin
    ensure_task_reminder_fields!
    WebhookTaskReminder::Scheduler.start!
  rescue => e
    Rails.logger.error "[WebhookPlugin] Failed: #{e.class}: #{e.message}"
  end
end
```

## 可能的问题和解决方案

### 问题1：数据库表不存在

**症状：** 启动时数据库错误

**解决：**
```bash
# 创建数据库锁表
rake webhook:create_lock_table RAILS_ENV=production

# 或者运行数据库迁移
rails db:migrate RAILS_ENV=production
```

### 问题2：依赖缺失

**症状：** `uninitialized constant` 或 `LoadError`

**解决：**
```bash
# 检查插件文件是否存在
ls -la lib/webhook_task_reminder/

# 重新安装依赖
bundle install
```

### 问题3：初始化时机问题

**症状：** 在 Rails 初始化完成前尝试访问数据库

**解决：**（已实施）添加异常处理

## 最小化配置

如果任务提醒功能暂时不需要，可以：

1. **保持任务提醒功能禁用**（当前状态）
   - 不设置 `task_reminder_enabled: true`
   - Webhook 通知功能仍然正常工作

2. **检查其他功能是否正常**
   - Webhook 通知：正常
   - 状态通知：正常
   - 子项目同步：正常

## 获取更多帮助

如果问题仍然存在，请提供：

1. **完整的日志输出**
   ```bash
   docker logs <container_name> 2>&1 | tee full.log
   ```

2. **Redmine 和 Ruby 版本**
   ```bash
   docker exec -i <container_name> rails --version
   docker exec -i <container_name> ruby --version
   ```

3. **插件文件列表**
   ```bash
   docker exec -i <container_name> ls -la plugins/redmine_webhook/lib/
   ```

## 紧急恢复

如果急需恢复服务：

1. **临时禁用插件**
   - 将 `init.rb` 重命名为 `init.rb.disabled`
   - 重启服务
   - Redmine 将不加载此插件

2. **回滚到之前的版本**
   - 使用 git 回滚到上一个提交
   - `git log` 查看提交历史
   - `git checkout <commit-hash>`

## 当前代码修改总结

已完成的修改：
- ✓ 数据库锁实现（多容器部署支持）
- ✓ 默认使用数据库锁
- ✓ 改进在岗用户判断（空值默认为在岗）
- ✓ 改进@提醒逻辑（多个用户相同手机号）
- ✓ 添加异常处理
- ✓ 移除自动加载的诊断脚本

待测试：
- ? 服务启动（当前禁用）
- ? 任务提醒功能（当前禁用）
- ? 多容器部署去重（当前禁用）

## 下一步

请告诉我：
1. 服务现在是否能正常启动？
2. 如果能启动，请提供完整的错误日志，我会进一步排查问题。

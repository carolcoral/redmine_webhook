# 多机部署配置指南

## 问题

在多机部署环境下，如果每个实例都在运行任务提醒定时器，会导致相同项目的任务提醒消息被发送多次。

## 解决方案

使用分布式锁确保同一时刻只有一个实例执行任务提醒。

## 1. 配置缓存后端

### 推荐方案：使用 Redis

在 `config/database.yml` 或环境变量中配置：

```yaml
# config/database.yml
production:
  cache:
    store: redis_cache_store
    options:
      url: redis://localhost:6379/2
      namespace: redmine_webhook
      expires_in: 1.hour
```

或使用环境变量：

```bash
export REDIS_URL="redis://redis-server:6379/2"
```

### 备选方案：使用 Memcached

```yaml
# config/database.yml
production:
  cache:
    store: mem_cache_store
    options:
      - memcached1:11211
      - memcached2:11211
      namespace: redmine_webhook
      expires_in: 1.hour
```

## 2. 不推荐的方案

### 文件缓存 (FileStore)

```yaml
cache: file_store, "/path/to/cache"
```

**问题**：不支持分布式锁，每个实例有自己的文件系统，无法共享锁状态。

### 内存缓存 (MemoryStore)

```yaml
cache: memory_store
```

**问题**：不支持分布式锁，每个实例有自己的内存空间，无法共享锁状态。

## 3. 验证配置

运行检查命令：

```bash
rails runner "puts Rails.cache.class.name"
rake webhook:check_cache RAILS_ENV=production
```

期望输出：

```
缓存存储类型: ActiveSupport::Cache::RedisCacheStore
✓ 使用 Redis 缓存，支持分布式锁，适合多机部署
✓ 缓存存储支持 unless_exist (支持分布式锁)
线程1: 获取锁成功, token=xxx
线程2: 获取锁失败 (被其他线程占用) ✓ 正确行为
```

## 4. 检查锁是否正常工作

查看日志：

```bash
tail -f log/production.log | grep -E "\[CacheLock\]|\[WebhookTaskReminder\]"
```

正常情况下的日志：

```
[WebhookTaskReminder] Attempting to acquire lock for project 123 at 2026-03-11 09:00
[CacheLock] Acquired lock: redmine_webhook:task_reminder:sent:project:123:2026-03-11:0900
[WebhookTaskReminder] Lock acquired for project 123, processing task reminders
[WebhookTaskReminder] Found 3 users with no tasks in project 123: 张三, 李四, 王五
[WebhookTaskReminder] Task reminder sent successfully for project 123
```

**其他实例的日志（同一个项目同一时间）**：

```
[WebhookTaskReminder] Attempting to acquire lock for project 123 at 2026-03-11 09:00
[CacheLock] Lock already exists: redmine_webhook:task_reminder:sent:project:123:2026-03-11:0900
# 任务不会执行，直接跳过
```

## 5. 常见问题

### 问题：仍然收到重复消息

**可能原因1**：缓存后端不支持分布式锁

```bash
rake webhook:check_cache RAILS_ENV=production
```

如果显示"不支持分布式锁"，请切换到 Redis 或 Memcached。

**可能原因2**：缓存后端配置不一致

确保所有实例连接到同一个缓存服务器：

```bash
# 在每个实例上检查
rails runner "puts Rails.cache.redis.info['redis_version']"
```

所有实例应该返回相同的 Redis 服务器信息。

**可能原因3**：缓存命名空间不一致

确保所有实例使用相同的命名空间：

```yaml
# config/database.yml
cache:
  namespace: redmine_webhook  # 所有实例必须一致
```

**可能原因4**：时间不同步

确保所有服务器的时间同步：

```bash
# 检查时间
date

# 使用 NTP 同步时间
sudo ntpdate -u time.nist.gov
```

### 问题：日志显示"Lock already exists"但仍然发送消息

这说明锁机制在起作用，但之前的锁可能没有正确清理。

清理旧锁：

```bash
rake webhook:clear_locks RAILS_ENV=production
```

### 问题：检查显示支持分布式锁，但仍然重复

检查 Redis/Memcached 的连接：

```bash
# Redis
redis-cli
> INFO replication
# 应该看到 connected_slaves 或 connected_replicas 数量 > 0

# Memcached
telnet localhost 11211
> stats
# 检查 curr_connections
```

## 6. 性能优化

### Redis 配置建议

```yaml
# config/database.yml
production:
  cache:
    store: redis_cache_store
    options:
      url: redis://redis-server:6379/2
      namespace: redmine_webhook
      expires_in: 1.hour
      connect_timeout: 5
      read_timeout: 5
      write_timeout: 5
      reconnect_attempts: 3
```

### Memcached 配置建议

```yaml
# config/database.yml
production:
  cache:
    store: mem_cache_store
    options:
      - "memcached1:11211"
      - "memcached2:11211"
      namespace: redmine_webhook
      expires_in: 1.hour
      failover: true
      retry: 3
```

## 7. 监控建议

### 监控锁的获取情况

```bash
# 统计锁获取成功和失败的次数
tail -f log/production.log | grep "\[CacheLock\]" | \
  grep -E "Acquired lock|Lock already exists" | \
  awk '{print $NF}' | sort | uniq -c
```

### 监控任务提醒执行

```bash
# 统计每个项目的任务提醒次数
tail -f log/production.log | grep "Task reminder sent" | \
  grep -o "project [0-9]*" | \
  sort | uniq -c
```

## 8. 升级步骤

### 从单机迁移到多机

1. **备份现有数据**
   ```bash
   rake db:backup RAILS_ENV=production
   ```

2. **配置 Redis/Memcached**
   ```yaml
   # config/database.yml
   cache:
     store: redis_cache_store
     options:
       url: redis://redis-server:6379/2
   ```

3. **验证缓存配置**
   ```bash
   rake webhook:check_cache RAILS_ENV=production
   ```

4. **重启应用**
   ```bash
   # 多机部署：逐个重启，确保平滑过渡
   # 第一个实例
   systemctl restart redmine-instance1
   # 等待几秒
   # 第二个实例
   systemctl restart redmine-instance2
   ```

5. **监控日志**
   ```bash
   tail -f log/production.log | grep -E "\[CacheLock\]|\[WebhookTaskReminder\]"
   ```

6. **验证功能**
   - 确保任务提醒只发送一次
   - 确认日志显示锁正常工作
   - 测试所有实例都能正常处理其他请求

## 9. 回滚方案

如果新配置有问题，可以快速回滚到单机模式：

```yaml
# config/database.yml
production:
  cache:
    store: memory_store
```

然后重启应用：

```bash
systemctl restart redmine
```

注意：回滚到单机模式后，需要确保只有一个实例在运行。

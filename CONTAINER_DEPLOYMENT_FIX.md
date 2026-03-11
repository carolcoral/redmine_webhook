# 多容器部署重复发送问题解决方案

## 问题描述

在多容器部署环境下，即使挂载相同的文件夹和使用相同的数据库，任务提醒消息仍然被重复发送。

## 根本原因

容器化部署时，每个容器都有自己独立的内存空间，导致内存缓存（MemoryStore）无法跨容器共享。即使检测到缓存不支持分布式锁，如果数据库锁表不存在或创建失败，锁机制就会失效。

## 解决方案

### 方案1：强制使用数据库锁（推荐）

**优点：**
- ✓ 所有容器共享同一个数据库，天然支持分布式锁
- ✓ 可靠性高，不会因为缓存问题导致重复
- ✓ 无需额外的缓存服务

**步骤：**

1. 创建数据库锁表：
```bash
rake webhook:create_lock_table RAILS_ENV=production
```

2. 设置环境变量强制使用数据库锁：
```bash
# 在 docker-compose.yml 中添加
environment:
  - WEBHOOK_FORCE_DB_LOCK=true
```

或者
```bash
# 在容器的启动命令中添加
export WEBHOOK_FORCE_DB_LOCK=true
```

3. 重启所有容器：
```bash
docker-compose restart
```

4. 查看日志确认：
```bash
docker-compose logs -f | grep -E "\[WebhookTaskReminder\]|\[DatabaseLock\]"
```

期望看到：
```
[WebhookTaskReminder] Force using database lock (WEBHOOK_FORCE_DB_LOCK=true)
[WebhookTaskReminder] Lock backend: WebhookTaskReminder::DatabaseLock
[DatabaseLock] Acquired lock: redmine_webhook:task_reminder:sent:project:123:2026-03-11:0900
```

### 方案2：使用外部 Redis 缓存

**优点：**
- ✓ 性能更好
- ✓ 支持更多功能

**步骤：**

1. 在 docker-compose.yml 中添加 Redis 服务：
```yaml
services:
  redis:
    image: redis:7-alpine
    ports:
      - "6379:6379"
    volumes:
      - redis_data:/data

  redmine:
    # ... 其他配置
    environment:
      - REDIS_URL=redis://redis:6379/2
    depends_on:
      - redis
```

2. 在 config/database.yml 或环境变量中配置：
```yaml
# config/database.yml
production:
  cache:
    store: redis_cache_store
    options:
      url: <%= ENV.fetch('REDIS_URL', 'redis://localhost:6379/2') %>
      namespace: redmine_webhook
      expires_in: 1.hour
```

3. 重启容器：
```bash
docker-compose down
docker-compose up -d
```

### 方案3：混合方案（数据库锁 + 定期清理）

**优点：**
- ✓ 最大程度避免重复发送
- ✓ 定期清理过期锁，避免锁表膨胀

**步骤：**

1. 设置环境变量：
```bash
export WEBHOOK_FORCE_DB_LOCK=true
```

2. 创建定时任务清理过期锁（每天凌晨3点）：
```bash
# 添加到 crontab
0 3 * * * cd /path/to/redmine && RAILS_ENV=production rake webhook:cleanup_expired_locks
```

或在 docker-compose.yml 中使用 cron 容器：
```yaml
services:
  cron:
    image: redmine:latest
    command: >
      sh -c "echo '0 3 * * * cd /usr/src/redmine && RAILS_ENV=production rake webhook:cleanup_expired_locks' | crontab - && crond -f"
    environment:
      - WEBHOOK_FORCE_DB_LOCK=true
    depends_on:
      - redmine
```

## 验证步骤

### 1. 检查锁表是否存在

```bash
docker-compose exec redmine rails runner "
if ActiveRecord::Base.connection.table_exists?(:webhook_locks)
  puts '✓ 锁表已存在'
  puts \"记录数: #{WebhookTaskReminder::WebhookLock.count}\"
else
  puts '✗ 锁表不存在'
end
"
```

### 2. 查看当前使用的锁后端

```bash
docker-compose logs | grep "Lock backend:"
```

期望看到：
```
[WebhookTaskReminder] Lock backend: WebhookTaskReminder::DatabaseLock
```

### 3. 测试锁的获取

```bash
docker-compose exec redmine rails runner "
lock = WebhookTaskReminder::DatabaseLock.new
test_key = 'test_lock_' + SecureRandom.hex(8)
token1 = lock.acquire(test_key, ttl: 10)
if token1
  puts '✓ 第一次获取锁成功: ' + token1
else
  puts '✗ 第一次获取锁失败'
end

token2 = lock.acquire(test_key, ttl: 10)
if token2
  puts '✗ 第二次获取锁成功（不应该成功）'
else
  puts '✓ 第二次获取锁失败（正确）'
end

# 清理
WebhookTaskReminder::WebhookLock.where(key: test_key).delete_all
"
```

### 4. 手动触发任务提醒

```bash
docker-compose exec redmine rake webhook:trigger_reminder PROJECT_ID=123 RAILS_ENV=production
```

### 5. 查看日志

```bash
# 查看所有容器的日志
docker-compose logs -f | grep -E "\[WebhookTaskReminder\]|\[DatabaseLock\]"

# 或者查看特定容器的日志
docker-compose logs -f redmine | grep -E "\[WebhookTaskReminder\]|\[DatabaseLock\]"
```

期望看到（在一个容器中）：
```
[WebhookTaskReminder] Attempting to acquire lock for project 123 at 2026-03-11 09:00
[DatabaseLock] Acquired lock: redmine_webhook:task_reminder:sent:project:123:2026-03-11:0900
[WebhookTaskReminder] Lock acquired for project 123, processing task reminders
[WebhookTaskReminder] Found 4 users with no open tasks in project 123: 张三, 李四, 王五, 赵六
[WebhookTaskReminder] Task reminder sent successfully for project 123
```

期望看到（在其他容器中）：
```
[WebhookTaskReminder] Attempting to acquire lock for project 123 at 2026-03-11 09:00
[DatabaseLock] Lock already exists: redmine_webhook:task_reminder:sent:project:123:2026-03-11:0900
# 任务不会执行
```

## 常见问题

### Q1: 设置了环境变量但还是重复发送

**原因：** 环境变量没有生效

**解决：**
1. 检查环境变量是否正确设置：
```bash
docker-compose exec redmine env | grep WEBHOOK
```

2. 重启容器：
```bash
docker-compose restart redmine
```

3. 确认锁后端：
```bash
docker-compose logs | grep "Lock backend:"
```

### Q2: 数据库锁表创建失败

**原因：** 数据库权限不足或表已存在

**解决：**
1. 手动创建锁表：
```sql
CREATE TABLE IF NOT EXISTS webhook_locks (
  id SERIAL PRIMARY KEY,
  key VARCHAR(255) NOT NULL UNIQUE,
  value VARCHAR(255) NOT NULL,
  expires_at TIMESTAMP NOT NULL,
  created_at TIMESTAMP NOT NULL,
  updated_at TIMESTAMP NOT NULL
);

CREATE INDEX IF NOT EXISTS index_webhook_locks_on_key ON webhook_locks(key);
```

2. 或使用 Rails 迁移：
```bash
docker-compose exec redmine rails runner "WebhookTaskReminder::DatabaseLock.create_lock_table"
```

### Q3: 锁表数据过多

**原因：** 没有定期清理过期锁

**解决：**
```bash
# 手动清理
docker-compose exec redmine rake webhook:cleanup_expired_locks RAILS_ENV=production

# 设置定时任务自动清理
0 3 * * * cd /path/to/redmine && RAILS_ENV=production rake webhook:cleanup_expired_locks
```

### Q4: 日志显示"Lock already exists"但还是重复发送

**原因：** 锁获取失败后没有正确跳过任务执行

**解决：** 检查日志中的错误信息，可能是其他异常导致代码继续执行

## 推荐配置

### docker-compose.yml 示例

```yaml
version: '3.8'

services:
  redis:
    image: redis:7-alpine
    ports:
      - "6379:6379"
    volumes:
      - redis_data:/data

  postgres:
    image: postgres:15-alpine
    environment:
      POSTGRES_DB: redmine
      POSTGRES_USER: redmine
      POSTGRES_PASSWORD: redmine
    volumes:
      - postgres_data:/var/lib/postgresql/data

  redmine1:
    image: redmine:latest
    environment:
      - WEBHOOK_FORCE_DB_LOCK=true
      # 或使用 Redis
      # - REDIS_URL=redis://redis:6379/2
    volumes:
      - redmine_files:/usr/src/redmine/files
      - redmine_plugins:/usr/src/redmine/plugins
    depends_on:
      - postgres
      - redis

  redmine2:
    image: redmine:latest
    environment:
      - WEBHOOK_FORCE_DB_LOCK=true
    volumes:
      - redmine_files:/usr/src/redmine/files
      - redmine_plugins:/usr/src/redmine/plugins
    depends_on:
      - postgres
      - redis

volumes:
  redis_data:
  postgres_data:
  redmine_files:
  redmine_plugins:
```

## 快速修复

### 默认行为（无需配置）

**重要：从现在开始，默认使用数据库锁，无需任何配置！**

系统会自动：
1. 使用数据库锁（适用于多容器部署）
2. 自动创建锁表（如果不存在）
3. 避免重复发送消息

如果不想使用数据库锁，需要明确设置环境变量：
```bash
export WEBHOOK_USE_CACHE_LOCK=true
```

### 验证默认行为

1. **创建锁表（自动创建，也可手动创建）：**
```bash
rake webhook:create_lock_table RAILS_ENV=production
```

2. **重启容器：**
```bash
docker-compose restart
```

3. **验证日志：**
```bash
docker-compose logs | grep "Lock backend:"
```

期望输出：
```
[WebhookTaskReminder] Default using database lock (suitable for multi-container deployment)
[WebhookTaskReminder] Lock backend: WebhookTaskReminder::DatabaseLock
```

### 环境变量说明

| 环境变量 | 值 | 说明 | 使用场景 |
|---------|---|------|---------|
| `WEBHOOK_USE_CACHE_LOCK` | `true` | 强制使用缓存锁 | 单容器部署，且有Redis/Memcached |
| `WEBHOOK_FORCE_DB_LOCK` | `true` | 强制使用数据库锁 | 明确指定使用数据库锁 |
| (不设置) | - | 默认使用数据库锁 | 多容器部署（推荐） |

### 配置示例

#### 场景1：多容器部署（默认，推荐）

**无需任何配置，系统自动使用数据库锁。**

```yaml
# docker-compose.yml
services:
  redmine1:
    image: redmine:latest
    # 无需任何环境变量

  redmine2:
    image: redmine:latest
    # 无需任何环境变量
```

#### 场景2：有Redis缓存，想使用缓存锁

```yaml
# docker-compose.yml
services:
  redis:
    image: redis:7-alpine

  redmine:
    image: redmine:latest
    environment:
      - WEBHOOK_USE_CACHE_LOCK=true  # 明确指定使用缓存锁
      - REDIS_URL=redis://redis:6379/2
    depends_on:
      - redis
```

#### 场景3：多容器部署，想确保使用数据库锁

```yaml
# docker-compose.yml
services:
  redmine:
    image: redmine:latest
    environment:
      - WEBHOOK_FORCE_DB_LOCK=true  # 明确指定使用数据库锁
```

这样设置后，所有容器共享同一个数据库，锁机制将正常工作，不会再重复发送消息。

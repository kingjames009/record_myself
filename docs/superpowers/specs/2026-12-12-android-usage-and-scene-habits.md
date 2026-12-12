# Android 使用数据采集 + 场景化习惯改造 需求与设计

- 日期：2026-12-12
- 项目：`record_myself`
- 代码基线：当前工作区（Alembic head = `d1e4f5a6b7c8`）
- 目标读者：直接照本文档写代码的开发 Agent
- 一句话目标：把「靠用户手记 + 主动打开 App」的习惯系统，改成「自动取手机真实使用数据 + 不打开 App 也能被提示」的系统，用来处理上班和下班都在手机上刷短视频的问题。

---

## 1. 背景与问题

现有习惯系统（2026-12-11 上线）已有：身份卡、下班仪式卡、两分钟计时、冲动暂停、环境清单、习惯日志、身份票数。代码位置：`backend/app/services/habits.py`、`backend/app/api/habits.py`、`client/lib/features/today/habit_home_card.dart`。

四个核心问题，按严重程度排序：

1. **提示在 App 里，而 App 和抖音在同一台手机上。** 用户要先解锁、找到「记一下」、打开、等首页加载，才看得到「下班仪式」；刷短视频是零步。干预窗口只有「解锁前」和「首屏」，现在两个都没占。
2. **数据全靠自报，必然低估。** 用户不会在刷完 20 分钟后精确记「刷了 20 分钟」，统计里的娱乐时长只是冰山一角，复盘和问题卡都建立在失真数据上。
3. **高频行为没法靠「点按钮」拦。** 一天刷几十次，不会有几十次打开 App 点「想刷了？」的意愿；等意识到，行为已经发生。
4. **场景只有一个（下班到家），实际有四个。** 工作卡住时、午休闲着、到家躺下、睡前，提示物和替代动作都不同。

已确认的外部条件：用户主要在 Android 手机上刷；系统提供了 UsageStats 与数字健康（专注模式、应用限额），不需要自研屏蔽。

---

## 2. 目标与非目标

### 2.1 目标（每条都要可验收）

| ID | 目标 |
|---|---|
| G1 | Android 端自动采集短视频/娱乐类 App 的前台时长与当日解锁次数，无需用户手记 |
| G2 | 不打开 App 也能看到提示：桌面小组件 + 每日定时通知 |
| G3 | 首页按当前时段只展示一张场景卡（工作/午休/到家/睡前），其余折叠 |
| G4 | 习惯可增删改：场景、两分钟版本、提示、顺口溜、叠加，全部可在客户端编辑 |
| G5 | 身份票数按真实行为计算并去重，单日/单周不重复计票 |
| G6 | 环境清单从「每天打勾」改成「一次性配置 + 每周复核一次」 |
| G7 | 复盘 prompt 接入真实使用数据与习惯数据（升到 `m4-v4`） |

### 2.2 非目标（明确不做，不要实现）

- 不做自动屏蔽、无障碍服务强制拦截、后台高频轮询。理由：历史方案已证明会误伤其他网页/应用，且国产 ROM 会杀进程。
- 不做 iOS 采集与小组件（iOS 只保证页面能打开、显示「当前平台不支持自动采集」）。
- 不做 Web 端采集。
- 不做社交、排行榜、积分商城、等级。
- 不做精确到秒的使用时长；UsageStats 的日聚合精度足够。
- 不改现有解析链路（`m2-v6`）与五个复盘分节的标题结构。

---

## 3. 现有代码约束（实现时必须遵守）

### 3.1 后端

- FastAPI + SQLAlchemy 2 async + Alembic + PostgreSQL。
- 统一错误体：`{"code": "...", "message": "..."}`，用 `app/api/deps.py` 的 `api_error(status, code, message)`。
- 认证：`Depends(get_current_user)`；会话：`Depends(get_session)`。
- 时区：所有「自然日」必须用 `user.timezone` 换算，参考 `app/services/daytime.py` 的 `day_bounds_utc`。
- 限流：`app/core/ratelimit.py`，按路径前缀配置，新增前缀要同步加配置项。
- 新迁移的 `down_revision` 必须是 `d1e4f5a6b7c8`，文件名 `e2f5a6b7c8d9_usage_and_scene_habits.py`，`downgrade()` 必须写全。
- 测试不连真实 LLM/邮件，沿用 `tests/conftest.py` 的 fixture 风格。

### 3.2 客户端

- Flutter + Riverpod + go_router + dio。
- 请求统一走 `ApiClient`（`client/lib/data/api_client.dart`）：`get/post/put/patch/delete`，已处理 Bearer 与 401 刷新。**不要新建 Dio 实例。**
- 仓储层：`client/lib/data/*_repository.dart`，抽象类 + Http 实现，Provider 注册在 `client/lib/state/providers.dart`。
- 页面风格：加载骨架、空态一句话、错误态带「重试」；SnackBar 文案简短，不出现羞辱性表达。
- `flutter analyze` 必须零 issue，`flutter test` 必须全绿。

### 3.3 Android

- `namespace` / `applicationId`：`com.example.record_myself`
- `minSdk`：使用 `flutter.minSdkVersion`（当前 21），`compileSdk`/`targetSdk` 跟随 Flutter。
- `MainActivity`：`client/android/app/src/main/kotlin/com/example/record_myself/MainActivity.kt`（当前只有一行）。
- 现有依赖只有 `dio / flutter_riverpod / go_router / flutter_secure_storage / uuid / intl / fl_chart / shared_preferences`，**没有通知、小组件、权限插件**。
- 侧载 APK 发布，不上 Google Play，可以声明 `QUERY_ALL_PACKAGES`。

---

## 4. 总体设计

### 4.1 数据流

```
Android UsageStatsManager
        │ 按本地自然日聚合（不入库原始事件）
        ▼
MethodChannel: record_myself/usage
        │ {date, apps[], unlockCount, firstUnlockAt, screenOnMinutes}
        ▼
Flutter 同步器（打开 App / 回到前台 / 手动刷新时触发）
        │ POST /api/v1/usage/sync  （按天全量覆盖，幂等）
        ▼
PostgreSQL: app_usage_daily / device_daily
        │
        ├─ GET /usage/day、/usage/range → 首页数字、使用页、小组件
        ├─ GET /habits/overview → 今日使用摘要 + 身份票数
        └─ summaries payload → 复盘
```

### 4.2 两条硬原则

1. **服务端只存聚合结果**（每天每 App 一行），不存原始事件、不存使用时间线明细。既省空间，也降低隐私风险。
2. **同步是按天全量覆盖**，同一天重复同步结果一致（幂等），不产生重复行。

---

## 5. 后端改动

### 5.1 数据模型

#### 5.1.1 新表 `device_daily`

| 字段 | 类型 | 约束 |
|---|---|---|
| id | UUID | PK |
| user_id | UUID | FK users ON DELETE CASCADE，索引 |
| usage_date | DATE | 非空，索引 |
| unlock_count | INT | 非空，默认 0，CHECK 0..5000 |
| first_unlock_at | TIMESTAMPTZ | 可空 |
| screen_on_minutes | INT | 可空，CHECK 0..1440 |
| source | VARCHAR(16) | 非空，默认 `android` |
| synced_at | TIMESTAMPTZ | 非空 |
| created_at / updated_at | TIMESTAMPTZ | 继承 `TimestampMixin` |

唯一约束：`uq_device_daily_user_date (user_id, usage_date)`。

#### 5.1.2 新表 `app_usage_daily`

| 字段 | 类型 | 约束 |
|---|---|---|
| id | UUID | PK |
| user_id | UUID | FK users ON DELETE CASCADE，索引 |
| usage_date | DATE | 非空，索引 |
| package_name | VARCHAR(200) | 非空 |
| app_label | VARCHAR(100) | 非空 |
| app_category | VARCHAR(16) | 非空，`short_video / social / learning / tool / other` |
| foreground_minutes | INT | 非空，CHECK 0..1440 |
| launch_count | INT | 非空，默认 0，CHECK 0..10000 |
| first_used_at | TIMESTAMPTZ | 可空 |
| last_used_at | TIMESTAMPTZ | 可空 |

唯一约束：`uq_app_usage_user_date_package (user_id, usage_date, package_name)`。

**分类由服务端决定**，不信任客户端传来的 category：`app/services/usage.py` 里维护 `PACKAGE_CATEGORY` 常量表（见附录 A），未命中一律 `other`。这样以后加 App 不用发版。

#### 5.1.3 改表 `habits`

- 新增 `scene VARCHAR(24) NOT NULL DEFAULT 'anytime'`，CHECK `scene IN ('work_block','lunch','commute_home','before_sleep','anytime')`。
- 新增 `sort_order INT NOT NULL DEFAULT 0`。
- `mantra`、`stack_after` 已有字段，本次必须真正用起来（客户端可编辑、首页可展示）。

#### 5.1.4 改表 `habit_logs`

- 新增 `source VARCHAR(16) NOT NULL DEFAULT 'manual'`，取值 `manual / timer / widget / plan`。
- 新增唯一约束 `uq_habit_logs_habit_date (habit_id, log_date)`。

迁移里的去重规则（PostgreSQL）：

```sql
DELETE FROM habit_logs a
USING habit_logs b
WHERE a.habit_id = b.habit_id
  AND a.log_date = b.log_date
  AND (a.created_at, a.id) < (b.created_at, b.id);
```

即同一天同一习惯只保留 `created_at` 最新的一行；历史数据里最新一行通常就是 `continued`，符合「状态取最高」的语义。加唯一约束前必须先跑这段。

#### 5.1.5 改表 `environment_items`

- 新增 `configured_at TIMESTAMPTZ NULL`（首次配置完成时间）。
- 环境分语义变更：`configured / total`，不再按天统计。
- `environment_checks` 表**保留但停止写入**，代码里标 `# deprecated: 由 configured_at 取代`，二期再删，避免一次性改太多。

#### 5.1.6 新表 `environment_reviews`

| 字段 | 类型 | 约束 |
|---|---|---|
| id | UUID | PK |
| user_id | UUID | FK CASCADE |
| week_start | DATE | 非空（周一） |
| item_id | UUID | FK environment_items ON DELETE SET NULL，可空 |
| note | VARCHAR(120) | 可空 |

唯一约束：`uq_env_review_user_week (user_id, week_start)`。每周只能提交一次，保证「环境复核」最多 1 票。

#### 5.1.7 改表 `activities`

- 新增 `habit_id UUID NULL`，FK `habits.id` ON DELETE SET NULL，索引。用于把「两分钟启动」落进时间线与统计，并能回溯。

### 5.2 API 契约

所有接口前缀 `/api/v1`，均需登录。错误码沿用现有风格：`VALIDATION_ERROR`（422）、`NOT_FOUND`（404）、`RATE_LIMITED`（429）。

#### 5.2.1 `POST /usage/sync`

请求：

```json
{
  "date": "2026-12-12",
  "tz": "Asia/Shanghai",
  "unlock_count": 63,
  "screen_on_minutes": 300,
  "first_unlock_at": "2026-12-12T07:12:00+08:00",
  "apps": [
    {
      "package": "com.ss.android.ugc.aweme",
      "label": "抖音",
      "foreground_minutes": 42,
      "launch_count": 18,
      "first_used_at": "2026-12-12T08:03:00+08:00",
      "last_used_at": "2026-12-12T22:41:00+08:00"
    }
  ]
}
```

校验规则：

- `date` 必须是用户时区下的 `[今天-90天, 今天+1天]`，否则 422。
- `apps` 最多 100 条；`package` 匹配 `^[a-zA-Z0-9_.]{3,200}$`；重复 package 取最后一条。
- `foreground_minutes` 0..1440，`launch_count` 0..10000，`unlock_count` 0..5000，`screen_on_minutes` 0..1440。
- `tz` 与 `user.timezone` 不一致时**不报错**，只记 warning 日志（设备时区可能临时变化）。

写入语义（事务内）：

1. upsert `device_daily`（按 user + date）。
2. 删除该用户该日期下「不在本次 payload 里」的 `app_usage_daily` 行（处理应用被卸载后的残留）。
3. 逐条 upsert `app_usage_daily`，`app_category` 由服务端映射。
4. 返回：

```json
{
  "date": "2026-12-12",
  "apps": 1,
  "short_video_minutes": 42,
  "synced_at": "2026-12-12T22:45:10Z"
}
```

限流：新增配置 `rate_limit_usage_per_minute: int = 60`，路径前缀 `/api/v1/usage`。

#### 5.2.2 `GET /usage/day?date=YYYY-MM-DD`

```json
{
  "date": "2026-12-12",
  "synced": true,
  "short_video_minutes": 42,
  "total_foreground_minutes": 210,
  "unlock_count": 63,
  "screen_on_minutes": 300,
  "first_unlock_at": "2026-12-12T07:12:00+08:00",
  "recorded_video_minutes": 20,
  "apps": [
    {
      "package": "com.ss.android.ugc.aweme",
      "label": "抖音",
      "category": "short_video",
      "foreground_minutes": 30,
      "launch_count": 8,
      "last_used_at": "2026-12-12T22:41:00+08:00"
    }
  ]
}
```

- `synced=false`：该日没有任何 `device_daily` 记录，所有数字返回 0 / null。
- `recorded_video_minutes`：从 `activities` 里取当天 `behavior_key = '刷视频'` 且 `behavior_kind='did'` 的时长合计，用于展示「实际 vs 记录」的差距。
- `apps` 按 `foreground_minutes` 降序，最多 30 条。

#### 5.2.3 `GET /usage/range?start=YYYY-MM-DD&end=YYYY-MM-DD`

- 跨度最多 90 天，超出 422；`start > end` 422。
- 返回每天一行（缺失日期补 0，`synced=false`）+ 汇总：

```json
{
  "start": "2026-12-06",
  "end": "2026-12-12",
  "days": [
    {"date": "2026-12-06", "short_video_minutes": 55, "unlock_count": 71, "synced": true}
  ],
  "total_short_video_minutes": 312,
  "average_short_video_minutes": 44.6,
  "total_unlock_count": 430
}
```

#### 5.2.4 `GET /habits/overview`（扩展，保持向后兼容）

在现有字段基础上新增（只加不改）：

```json
{
  "today_usage": {
    "synced": true,
    "short_video_minutes": 42,
    "unlock_count": 63
  },
  "votes_breakdown": {
    "habits": 3,
    "urges": 1,
    "environment": 1,
    "plans": 2
  },
  "environment": [
    {"id": "…", "label": "手机放客厅/另一个房间", "configured": true, "configured_at": "2026-12-10T21:00:00+08:00"}
  ],
  "week_review": {"done": false, "item_id": null, "note": null},
  "habits": [
    {
      "id": "…",
      "name": "2 分钟壶铃",
      "kind": "good",
      "scene": "commute_home",
      "cue": "下班回家坐到沙发",
      "two_minute_version": "做 2 分钟壶铃",
      "mantra": "先动起来",
      "stack_after": null,
      "active": true,
      "today_status": "two_minute",
      "today_minutes": 2
    }
  ]
}
```

`today_usage` 取 `date` 参数的当天数据；`date` 缺省用用户时区今天。

#### 5.2.5 习惯 CRUD

- `POST /habits`：body 在现有基础上增加 `scene`、`sort_order`；`kind` 仍为 `good|bad`。
- `PATCH /habits/{habit_id}`：可改 `name / cue / two_minute_version / stack_after / mantra / active / scene / sort_order`。
- `DELETE /habits/{habit_id}`：**归档**（`active=false`），返回 204；不物理删除，保护历史日志。
- 校验：`scene` 必须属于枚举；`name` 1–60 字；其余字段沿用现有长度限制。

#### 5.2.6 `POST /habits/{habit_id}/log`（语义改为 upsert）

请求：`{"status": "two_minute|continued|skipped", "minutes": 2, "source": "timer"}`

行为：

- 同一天同一习惯只保留一行（依赖唯一约束）。
- 状态优先级：`continued > two_minute > skipped`；新状态优先级更高才覆盖，否则保留原状态。
- `minutes` 取两者最大值（`null` 视为 0）；最终至少为 2 分钟（当 status 为 `two_minute` 且未传 minutes 时）。
- 当最终状态为 `two_minute` 或 `continued` 时，写一条活动（见 5.4）。
- 返回 `{"status":"ok","log_id":"…","effective_status":"continued","effective_minutes":4}`。

#### 5.2.7 环境接口

- `PUT /habits/environment/{item_id}/configure`，body `{"configured": true}`：设置/清空 `configured_at`，返回 `{configured, configured_at}`。
- `POST /habits/environment/review`，body `{"item_id": "…|null", "note": "…"}`：写入本周（周一为 `week_start`）复核记录；同一周重复提交覆盖，不新增行；返回 `{"week_start":"…","votes":1}`。
- `PUT /habits/environment/{item_id}`（旧的每日打勾）**保留兼容**，但不再计入票数，响应中标注 `"deprecated": true`。

#### 5.2.8 统计扩展

`GET /stats/period` 的 `habit_summary` 增加字段（只加不改）：

```json
{
  "identity_statement": "我是一个先做两分钟的人",
  "votes": 7,
  "two_minute_count": 5,
  "urge_count": 9,
  "resisted_count": 4,
  "environment_completed": 3,
  "environment_total": 5,
  "short_video_minutes": 312,
  "unlock_count": 430,
  "plan_done_count": 4
}
```

`GET /stats/day` 增加 `usage` 字段，结构同 `GET /usage/day` 的摘要部分（不含 apps 明细）。

### 5.3 服务层规则

新增 `app/services/usage.py`，职责：

- `PACKAGE_CATEGORY` 映射与 `category_of(package)`。
- `short_video_minutes(rows)`：`app_category='short_video'` 的时长合计。
- `upsert_daily(session, user, payload)`：完成 5.2.1 的事务。
- `day_summary(session, user, date)` / `range_summary(session, user, start, end)`。

身份票数公式（`app/services/habits.py::overview`，替换现有 `votes` 计算）：

```
votes = habit_votes + urge_votes + environment_votes + plan_votes

habit_votes       = 本周（周一~今天）habit_logs 中 status ∈ (two_minute, continued)
                    且对应 habit.kind='good' 的 DISTINCT habit_id 数
urge_votes        = 本周 resisted=true 的 urge_logs 覆盖的 DISTINCT 自然日数（每天最多 1 票）
environment_votes = 本周 configured_at 落在本周的 environment_items 数
                    + 本周 environment_reviews 是否已提交（0 或 1）
plan_votes        = 本周 daily_plans 中 status='done' 的天数
```

`votes_breakdown` 必须返回这四项的分解，便于客户端展示「这票从哪来」。

### 5.4 习惯启动落活动流

`habit_log` 状态为 `two_minute` / `continued` 且**本次调用真正提升了状态**时，创建：

1. `Entry`：`raw_text = "两分钟启动：" + (two_minute_version or name)`，`status='parsed'`，`request_id = "habit:" + str(log.id)`，`llm_model=None`，`prompt_version='habit'`。`request_id` 复用现有唯一约束保证幂等。
2. `Activity`：`entry_id` 指向上面这条，`habit_id=habit.id`，`title = two_minute_version or name`，`category` 按习惯名映射（壶铃/运动→运动，读书→学习，手机放客厅→生活，其余→其他），`behavior_kind='did'`，`duration_minutes = minutes`，`time_precision='minute'`，`time_of_day` 由当前本地小时计算，`source='habit'`，`valence='positive'`。

已知限制（写进 README）：如果用户另外手记了同一段运动，会出现两倍时长；文案上用「启动：」前缀区分，不做自动合并。

### 5.5 复盘接入

`app/services/summaries.py`：

- `SUMMARY_PROMPT_VERSION` 改为 `m4-v4`。
- payload 增加两段（在「行为聚合」之前）：

```
使用数据（手机自动采集）：
- 短视频 312 分钟，解锁 430 次，日均 44.6 分钟
- 刷视频最多的一天：12/09 78 分钟
- 记录到的刷视频时长：40 分钟（自报明显低于实际）
习惯数据：
- 两分钟启动 5 次，延迟成功 4 次，身份票 7（习惯 3 / 冲动 1 / 环境 1 / 计划 2）
- 本周改动的环境：手机放客厅
- 高发时段：工作日上午 10:00–11:00
```

- 提示词在【本期事实】里要求引用「实际使用数据与自报数据的差距」；在【正负模式】里要求指出「哪个提示最容易触发」；【建议】必须给一个 10 分钟内能启动的动作；【下期观察】只观察一个提示。
- 五个分节标题不变，客户端无需改动。
- 没有使用数据时（`synced=false`）整段替换为「本期没有手机使用数据」，不得编造。

### 5.6 导出

`GET /export` 增加 `usage`（`device_daily` + `app_usage_daily`，按日期升序）与 `habits` / `habit_logs`，保持 `exported_at` 在最外层。

---

## 6. Android 采集

### 6.1 权限

在 `AndroidManifest.xml` 增加：

```xml
<uses-permission android:name="android.permission.PACKAGE_USAGE_STATS"
    tools:ignore="ProtectedPermissions" />
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />
<uses-permission android:name="android.permission.QUERY_ALL_PACKAGES"
    tools:ignore="QueryAllPackagesPermission" />
```

- `PACKAGE_USAGE_STATS` 是特殊权限，**无法弹窗申请**，只能跳 `Settings.ACTION_USAGE_ACCESS_SETTINGS` 引导用户手动开启；用 `AppOpsManager.checkOpNoThrow(OPSTR_GET_USAGE_STATS, uid, packageName)` 判断是否已授权。
- `QUERY_ALL_PACKAGES` 用于取 App 名称与图标；因为侧载发布，不涉及商店合规。
- 通知权限在 Android 13+ 需要运行时申请（`POST_NOTIFICATIONS`），拒绝后其他功能不受影响。

### 6.2 UsageStats 采集

Kotlin 侧新增 `UsageBridge.kt`，`MainActivity.configureFlutterEngine` 里注册：

```kotlin
MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "record_myself/usage")
```

方法定义：

| 方法 | 入参 | 返回 |
|---|---|---|
| `hasUsageAccess` | 无 | `Boolean` |
| `openUsageAccessSettings` | 无 | `null` |
| `queryDailyUsage` | `{startMillis: Long, endMillis: Long}` | 见下 |

`queryDailyUsage` 返回：

```json
{
  "unlockCount": 63,
  "screenOnMinutes": 300,
  "firstUnlockAtMillis": 1765... ,
  "apps": [
    {"package": "com.ss.android.ugc.aweme", "label": "抖音",
     "foregroundMillis": 2520000, "launchCount": 18,
     "lastUsedAtMillis": 1765...}
  ]
}
```

实现要点：

- 用 `UsageStatsManager.queryAndAggregateUsageStats(start, end)` 取每个包的前台毫秒；过滤 `foregroundMillis < 60000`（不足 1 分钟不传），最多保留 100 个包。
- 解锁次数：Android 9（API 28）及以上用 `queryEvents` 统计 `UsageEvents.Event.KEYGUARD_HIDDEN`，相邻事件间隔小于 2 秒的只算一次；API 28 以下退化为统计 `SCREEN_INTERACTIVE`。
- `screenOnMinutes`：用 `SCREEN_INTERACTIVE` / `SCREEN_NON_INTERACTIVE` 事件配对累加，配不上对时返回 `null`。
- 时间范围由 Flutter 侧按**本地自然日**传入（当天 00:00:00.000 到 23:59:59.999），Kotlin 不做跨天切分。
- 采集在后台线程执行，返回前不阻塞 UI；异常统一返回 `{"error": "..."} `，Flutter 侧降级为「本次未同步」。

### 6.3 包名映射（服务端常量，见附录 A）

客户端只传 package 与 label，**不传 category**。

### 6.4 同步策略

Flutter 侧新增 `client/lib/data/usage_repository.dart` 与 `usage_sync_service.dart`：

- 触发时机：App 启动后、从后台回到前台、用户下拉刷新、使用页手动「同步」、每天首次打开。
- 每次同步：今天 + 昨天；首次授权后回补最近 7 天。
- 串行执行，避免并发写；失败重试 2 次（间隔 2s / 5s），仍失败则本地记录 `last_sync_failed_at`，不弹错误弹窗，只在首页卡片显示「今天还没同步」。
- 本地缓存最近 7 天结果（`shared_preferences`，JSON），网络不可用时页面可用。
- 同步成功后刷新小组件数据。

### 6.5 数字健康 / 专注模式（不自研屏蔽）

- 设置页提供「打开系统专注模式」按钮，跳 `Settings.ACTION_SETTINGS` 下的数字健康页（尝试 `Intent("android.settings.SETTINGS")` 失败则打开应用详情页）。
- 提供「今天开了专注模式」勾选，写入 `habit_logs`（`source='manual'`，关联一个内置习惯「专注模式」）——只做记录，不做检测，界面文案明确写「需要你自己确认」。

---

## 7. 客户端 UI

### 7.1 首页改造（`today_page.dart`）

首屏结构（从上到下）：

1. **场景卡（唯一主卡，占首屏 60% 以上）**
2. 身份条（一行：身份语句 + 本周票数，点击进身份编辑）
3. 今日使用摘要（一行：`今天短视频 42 分钟 · 解锁 63 次`，未同步显示「今天还没同步」+「同步」）
4. 今日一事（折叠为一行，点击展开）
5. 时间线（默认只显示最近 3 条，底部「查看全部」）
6. 环境清单（默认折叠）

场景选择规则（按用户时区当前时间，命中第一条即返回）：

| 时间窗 | scene | 卡片标题 | 提示文案 | 两分钟动作 | 主按钮 |
|---|---|---|---|---|---|
| 09:00–12:00、14:00–18:00 | `work_block` | 工作时段 | 卡住的时候，不是刷手机的时候 | 手机放抽屉，写下下一句要做的事 | 记一次卡住 |
| 12:00–14:00 | `lunch` | 午休 | 饭后先站起来两分钟 | 站起来接水 / 走一圈 | 开始 2 分钟 |
| 18:00–22:30 | `commute_home` | 到家 | 先换鞋，手机放客厅 | 换运动服 + 2 分钟壶铃 | 开始 2 分钟 |
| 22:30–09:00 | `before_sleep` | 睡前 | 手机充电放客厅 | 读一页书 | 开始 2 分钟 |
| 其他/无匹配 | `anytime` | 现在 | 只做两分钟 | 用户自定义 | 开始 2 分钟 |

- 卡片内容取该 `scene` 下 `kind='good'` 且 `active=true` 的第一个习惯；没有则该场景显示「这个场景还没有习惯」+「添加」。
- 「记一次卡住」打开冲动弹层（复用 `UrgeDialog`），默认 trigger 预选 `habit`。
- 副文案固定一行：`身份票 本周 N · 今天启动 M 次`。
- 场景卡下方不出现任何统计图；统计入口保持在右上角。

### 7.2 使用数据页 `/usage`

- 顶部：今日短视频分钟数（大号）、解锁次数、与近 7 日均值对比（`↑12 分钟` / `↓8 分钟`）。
- 近 7 天柱状图（`fl_chart`，单系列），点击柱子切到对应日期。
- App 排行：`图标 + 名称 + 分钟 + 次数`，按分钟降序，前 10 个，其余折叠。
- 「实际 vs 记录」一行：`手机统计 42 分钟 / 你记录 20 分钟`，差距超过 2 倍时提示「记录明显偏低」。
- 未授权态：说明文案 + 「去开启使用权限」按钮（跳系统设置，回来时重新检查）。
- iOS/Web：显示「当前平台不支持自动采集」。

### 7.3 桌面小组件（Android）

- 名称：`HabitWidgetProvider`；`updatePeriodMillis = 1800000`（30 分钟）。
- 布局（4×2）：
  - 第一行：`今天`
  - 第二行（大号）：`42 分钟`
  - 第三行：`解锁 63 次 · 启动 2 次`
  - 右下：按钮 `2 分钟`
- 数据 key：`sv_minutes`、`unlock_count`、`start_count`、`updated_at`、`identity`。
- 更新时机：同步成功、习惯日志写入、App 退到后台、系统定时刷新。
- 按钮行为（MVP）：通过 `home_widget` 的 `HomeWidgetLaunchIntent` 打开 `recordmyself://today?start=1`，进入首页后自动弹出两分钟计时（一次点击从桌面到计时，比现在少两步）。
- 二期可选（本次不实现）：`HomeWidget.registerInteractivityCallback` 后台直接开始计时 + 本地通知提醒 2 分钟结束。
- 未同步态显示 `-- 分钟` + `点一下同步`。

### 7.4 每日通知

用 `flutter_local_notifications` + `timezone`，全部使用 `inexactAllowWhileIdle` 调度（不申请精确闹钟权限）。

| 时间 | 内容 | 点击跳转 | 默认 |
|---|---|---|---|
| 08:30 | `昨天刷了 42 分钟，解锁 63 次。今天先做两分钟。` | `/usage` | 开 |
| 18:20 | `到家了？先换鞋，手机放客厅。` | `/today` | 开 |
| 22:30 | `手机充电放客厅，今天到此为止。` | `/today` | 关 |

- 昨天无数据时文案改：`昨天没同步到使用数据，今天打开记一下补上。`
- 文案禁止出现「又」「总是」「自律失败」等评价性词。
- 设置页提供三个独立开关，状态存 `shared_preferences`；关闭即取消对应通知。
- 开机后重排（`RECEIVE_BOOT_COMPLETED`）。

### 7.5 习惯管理页 `/habits`

- 列表按 `scene` 分组，每组标题用 7.1 的场景名。
- 每行：名称 + 提示 + 两分钟版本 + 右滑「编辑 / 归档」。
- 新建/编辑表单字段：名称、类型（好/坏）、场景、提示（cue）、两分钟版本、顺口溜（mantra）、叠加在哪个习惯后（stack_after，下拉选其他习惯）、排序。
- 好习惯必须填「两分钟版本」，否则保存时提示「两分钟版本是启动的关键」。
- 归档需二次确认；归档后从首页消失，历史日志保留。
- 设置页入口「习惯管理」指向本页。

### 7.6 统计页问题卡

`problem_card.dart` 叙事顺序改为：

1. 第一行：`本周投了 7 票`（正向）
2. 第二行：`手机统计短视频 312 分钟，你记录 40 分钟`
3. 第三行（高发时段）：`工作日上午最多，10:00–11:00`
4. 第四行：`下一票：卡住时把手机放抽屉，做 2 分钟壶铃`
5. 保留原有 `未记录时长 N 条`、计划行，放在最后

删除「本期最该注意」这种带评判的标题，改为「本周事实」。

### 7.7 状态与空态

| 位置 | 空态 | 错误态 |
|---|---|---|
| 首页场景卡 | 这个场景还没有习惯 → 添加 | 加载失败 → 重试 |
| 使用摘要 | 今天还没同步 → 同步 | 同步失败 → 保留上次数字 + 「同步失败」 |
| 使用页 | 还没采集到数据 → 去开启权限 | 加载失败 → 重试 |
| 小组件 | `-- 分钟` + 点一下同步 | 同上 |
| 习惯管理 | 还没有习惯 → 新建 | 保存失败 → SnackBar |

---

## 8. 验收标准

### 8.1 功能

- 授权后打开 App，首页 5 秒内出现今日短视频分钟数与解锁次数（首次回补 7 天）。
- 同一天连续点两次「同步」，数据库 `app_usage_daily` 行数不变，数值不变。
- 跨天（23:59 → 00:01）后，新一天从 0 开始，前一天数据不被覆盖。
- 首页在 10:00 / 13:00 / 20:00 / 23:30 分别显示工作、午休、到家、睡前卡片。
- 新建一个场景为「睡前」的习惯，保存后首页在 23:30 显示它。
- 点一次「2 分钟」并完成，时间线出现一条 `启动：做 2 分钟壶铃`，统计页 `two_minute_count` +1，票数 +1（同一天重复点不加票）。
- 环境清单勾选一次后不再每天要求打勾，周复核一周只能提交一次。
- 复盘内容出现真实使用数字，且包含「实际 vs 记录差距」。
- 小组件 30 分钟内跟随数据更新；点「2 分钟」能一次进入计时。
- 关闭通知权限后，其余功能不受影响。

### 8.2 数据

- 服务端不存在任何原始使用事件表；只有按天聚合。
- 导出 JSON 含 usage 与 habits，字段与接口一致。
- 越权：A 用户无法读到 B 用户的 usage（用两个账号测试）。

### 8.3 性能

- 单次同步（30 个 App、7 天回补为 7 次请求）在 4G 下 < 5 秒。
- `GET /usage/day` P95 < 200ms（1000 行/用户量级）。
- 同步请求体 < 200KB。

---

## 9. 测试要求

### 9.1 后端（`backend/tests/`）

| 文件 | 覆盖点 |
|---|---|
| `test_usage_sync.py` | 首次同步落库；重复同步幂等；payload 缺失的 App 被删除；未知包归为 other；日期越界 422；分钟越界 422；`tz` 不一致仍 200 |
| `test_usage_api.py` | day 空态 `synced=false`；range 补零；range 跨度 91 天 422；`recorded_video_minutes` 计算 |
| `test_habits_scene.py` | scene 枚举校验；PATCH 改 scene；归档后 overview 不返回 |
| `test_habit_log_upsert.py` | 同日重复 log 只一行；状态优先级；minutes 取最大；唯一约束抛 IntegrityError 的兜底 |
| `test_habit_activity.py` | 两分钟启动生成 Entry + Activity；重复调用不重复生成（request_id 幂等）；`habit_id` 正确 |
| `test_environment_config.py` | configure 设置/清空；周复核一周只能一次；旧每日打勾不再计票 |
| `test_votes_breakdown.py` | 四项分解正确；跨周归零；同一天多次启动只算 1 票 |
| `test_summaries_usage.py` | payload 含使用数据；无数据时用替代文案；版本号 `m4-v4` |
| `test_export_usage.py` | 导出含 usage / habits；软删除数据不导出 |

所有新增用例必须能在没有真实 LLM、没有网络的情况下通过。

### 9.2 客户端（`client/test/`）

| 文件 | 覆盖点 |
|---|---|
| `usage_repository_test.dart` | 同步请求体；幂等重试；失败降级 |
| `usage_page_test.dart` | 空态/未授权态/正常态；排行截断 |
| `scene_card_test.dart` | 四个时间窗各自渲染正确卡片；无习惯时空态 |
| `habit_edit_page_test.dart` | 好习惯缺两分钟版本不能保存；归档二次确认 |
| `today_usage_summary_test.dart` | 未同步文案；同步后数字 |
| `problem_card_test.dart`（改） | 叙事顺序；正向票数在第一行 |

小组件与原生采集不做 Flutter 单元测试，列入下面的手工清单。

### 9.3 手工验收（真机，Android 12+ 各一台国产 ROM）

1. 全新安装 → 未授权 → 首页显示「今天还没同步」→ 点同步跳系统设置 → 授权返回 → 自动同步成功。
2. 抖音刷 3 分钟 → 回 App 同步 → 数字增加约 3 分钟（允许 ±1 分钟误差）。
3. 锁屏 10 分钟再打开 → 小组件数字与 App 内一致。
4. 关闭通知权限 → 首页、计时、统计均正常。
5. 重启手机 → 通知仍按设定时间到达（允许 ±15 分钟）。
6. 修改系统时区 → 首页「今天」的日期跟随设备变化，历史数据不乱。

---

## 10. 实施顺序（三个 PR）

### PR1：后端 usage + 迁移 + 测试

- 迁移 `e2f5a6b7c8d9`（新表、habits.scene、habit_logs 唯一约束与去重、environment 字段、activities.habit_id）。
- `services/usage.py`、`api/usage.py`、schemas。
- `habits` 服务与接口改造（票数、upsert、归档、环境配置）。
- summaries `m4-v4`、export 扩展。
- 全部后端测试 + README 更新。

**完成定义**：`uv run pytest -q` 全绿；迁移 `upgrade head` 与 `downgrade -1` 都能跑通。

### PR2：客户端采集 + 首页单卡 + 使用页

- Kotlin `UsageBridge`、Manifest 权限、授权引导。
- `usage_repository` / `usage_sync_service`。
- 首页场景卡重构、使用数据页、习惯管理页。
- 对应 widget test。

**完成定义**：真机完成 9.3 的 1、2、6；`flutter analyze` 零 issue；`flutter test` 全绿。

### PR3：小组件 + 通知 + 复盘展示

- `home_widget` + 原生布局 + deep link。
- `flutter_local_notifications` 三条通知与开关。
- 统计页问题卡叙事改造。
- 复盘弹层显示「实际 vs 记录」对比。

**完成定义**：9.3 全部通过；小组件在两种 ROM 上不崩。

---

## 11. 风险与对策

| 风险 | 对策 |
|---|---|
| 用户拒绝使用权限 | 全站降级：只显示「未同步」，其他功能不阻塞；每次启动最多引导一次，不反复弹 |
| 国产 ROM 限制后台/小组件被杀 | 小组件只读本地缓存，不依赖后台服务；在设置页加「允许自启动/后台运行」说明 |
| 通知权限被拒 | 不重试弹窗，设置页显示开关为灰色并说明原因 |
| UsageStats 数据缺失（部分 ROM 只保留 7 天） | 回补上限 7 天；超过范围不报错，返回空 |
| 习惯活动与手记重复计时 | 标题前缀「启动：」区分；统计文案不合并；README 标注已知限制 |
| 迁移去重误删 | 迁移前 `pg_dump`；`downgrade` 不恢复数据，README 写明不可逆 |
| 每日同步产生大量请求 | 只在 App 活跃时同步；单日全量覆盖，不做实时轮询 |
| 隐私 | 只存每日聚合；不存通知内容、不读聊天；导出包含 usage，用户可自查 |

---

## 12. 附录

### 附录 A：包名与分类常量

```python
PACKAGE_CATEGORY = {
    # short_video
    "com.ss.android.ugc.aweme": "short_video",        # 抖音
    "com.ss.android.ugc.aweme.lite": "short_video",   # 抖音极速版
    "com.ss.android.ugc.live": "short_video",         # 抖音火山版
    "com.smile.gifmaker": "short_video",              # 快手
    "com.kuaishou.nebula": "short_video",             # 快手极速版
    "com.google.android.youtube": "short_video",      # YouTube
    "tv.danmaku.bili": "short_video",                 # 哔哩哔哩
    "com.xingin.xhs": "short_video",                  # 小红书
    "com.zhiliaoapp.musically": "short_video",        # TikTok
    # social
    "com.tencent.mm": "social",                       # 微信（视频号无法单独拆分）
    "com.tencent.mobileqq": "social",
    "com.sina.weibo": "social",
    # learning
    "com.duolingo": "learning",
    "com.youdao.dict": "learning",
    # tool
    "com.android.chrome": "tool",
    "com.microsoft.emmx": "tool",
}
```

`category_of(package)`：命中返回映射值，否则 `other`。

### 附录 B：常量表

| 名称 | 值 |
|---|---|
| 回补天数 | 7 |
| 同步提前/滞后容忍 | 当天 + 昨天 |
| 单 App 最小计入时长 | 60 秒 |
| 单次同步 App 上限 | 100 |
| 范围查询上限 | 90 天 |
| 身份票：每习惯每天 | 1 |
| 身份票：冲动每天 | 1 |
| 身份票：环境复核每周 | 1 |
| 通知时间 | 08:30 / 18:20 / 22:30 |
| 小组件刷新 | 30 分钟 |
| usage 限流 | 60 次/分钟 |

### 附录 C：与《掌控习惯》四定律的对应

| 定律 | 本次改动 |
|---|---|
| 提示 | 桌面小组件、定时通知、场景卡按时间出现；坏习惯的提示通过系统专注模式与物理隔离削弱 |
| 渴求 | 场景卡只给一个替代动作；「记一次卡住」记录触发原因，用于找高发时段 |
| 反应 | 两分钟从「打开 App→找卡→点按钮」降为「桌面一次点击」；坏习惯靠系统限额增加摩擦（不自研） |
| 奖赏 | 启动即进时间线与统计，票数分解可见；不做排行榜与积分 |

### 附录 D：本次不做但已留接口

- 小组件后台直接开始计时（需要 `registerInteractivityCallback` + 前台服务）。
- 按 App 自动识别「学习视频」与「娱乐视频」（当前按包名粗分）。
- RAG 复盘、多 Agent、模型路由（属于另一条路线图）。
- 解析上下文可见化（O3）、快速补数据降打扰（O4）另开文档。
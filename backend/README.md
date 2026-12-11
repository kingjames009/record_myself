# record_myself API（M1 骨架）

## 本地启动

1. 启动数据库：
   ```bash
   cd deploy
   docker compose up -d db
   ```
2. 配置环境：
   ```bash
   cd backend
   cp .env.example .env
   ```
   （Windows PowerShell：`Copy-Item .env.example .env`）
3. 安装依赖并迁移：
   ```bash
   uv sync
   uv run alembic upgrade head
   ```
4. 启动 API：
   ```bash
   uv run uvicorn app.main:app --reload --port 8000
   ```

## 测试

```bash
cd backend
uv run pytest -q
```

测试需要可连的 Postgres（默认 `postgresql+asyncpg://postgres:postgres@localhost:5434/record_test`，
可用 `TEST_DATABASE_URL` 覆盖）。若数据卷已初始化过，容器入口脚本里的 `initdb` 不会重跑、
`record_test` 库可能不存在，需先手工建库：

```bash
docker compose -f ../deploy/docker-compose.yml exec db createdb -U postgres record_test
```

## 冒烟

```bash
cd backend
uv run python scripts/smoke.py
```

## M2 解析

条目创建后由 LLM 解析成一句话里的结构化活动（标题、时长、`outcomes` 状态词、
`behavior_kind: did | did_not`、`intensity`），时长未知时为 `null`，`did_not` 从不带时长。

LLM 配置写进 `backend/.env`（示例见 `.env.example`）：

```bash
LLM_BASE_URL=https://api.deepseek.com
LLM_API_KEY=
LLM_MODEL=deepseek-chat
LLM_TIMEOUT_SECONDS=20
```

- **没配 `LLM_API_KEY`**（或模型调用失败）时，条目仍会落库并保留原文，状态为 `failed`。
  补好配置后可以手动重试：
  `POST /api/v1/entries/{id}/reparse`。重解析成功会替换 AI 活动、保留手动活动；
  重解析失败则保留旧活动。
- **配好 key 后**可以跑 78 条真实评估集（需要可用的 API）：

  ```bash
  cd backend
  uv run python scripts/eval_parser.py
  ```

  脚本逐条打印 `FAIL`，最后输出 `accuracy=xx% (passed/78)`，目标 ≥ 90%；
  低于 90%（或缺少 key）时退出码非 0。

  > 2026-11-17 用 DeepSeek `deepseek-chat` 实测：**50/50（100%）**，提示词版本 `m2-v3`。
  > 同轮端到端实测：注册 → 输入"今天早上起床没玩手机，下午散步30分钟，回来神清气爽"
  > → 解析出 2 条活动（`did_not` 休息娱乐 + `did` 运动 30 分钟 / outcomes 神清气爽）
  > → 周统计 `did=1, did_not=1, duration=30, self_control=1` → 生成 349 字周报 → 导出 → 注销，全部通过。

## M3 统计

日/周/月三个只读端点（均需登录，按 `users.timezone` 归属）：

| 端点 | 说明 |
| --- | --- |
| `GET /api/v1/stats/day?date=YYYY-MM-DD` | 单日汇总 + `timeline`（当天活动列表） |
| `GET /api/v1/stats/week?week_start=YYYY-MM-DD` | 整周汇总 + 7 天 `days` 桶 + `previous`（上一周同口径） |
| `GET /api/v1/stats/month?month=YYYY-MM` | 整月汇总 + 每天 `days` 桶 + `previous`（上一月同口径） |

- `week_start` 会自动归一为所在周的周一（传周中任意一天都返回同一整周数据），
  响应里的 `week_start` 是归一后的周一。
- `month` 只接受 `YYYY-MM`；`2026-13`、`2026-1` 这类非法月份返回 422 `VALIDATION_ERROR`。

口径要点：

- **分类只算 `did`**：`categories` 的次数和时长都只统计 `behavior_kind == "did"` 的活动，
  `did_not` 永远不进分类。
- **`did_not` 单独统计**：`did_not_count` 计总数；`valence == positive` 记为「自律」
  （`self_control_count`），`valence == negative` 记为「未完成」（`missed_count`），
  `self_control_rate = 自律 / (自律 + 未完成)`，没有样本时为 `null`。
- **情绪按活动加权**：`mood_average` 是「每条带 `mood_score` 的活动各记一票」的算术平均
  （不按天、不按分类加权），没有样本时为 `null`。
- **周/月含上一周期对比**：`previous` 用同一套口径统计上一周/上一月，字段为
  `did_count / total_duration_minutes / mood_average / self_control_count / missed_count`。
- **按用户时区归属**：先用用户时区把自然日换算成 UTC 区间再查库，所以本地 23:30 的记录
  归当天、次日 00:30 归次日；软删除的条目/活动不计入，跨用户数据互不可见。
- 日/周/月共用 `app/services/stats.py` 里的同一套聚合函数，因此日视图的数字与
  周/月里对应那一格（`days[i]`）始终一致。

### 行为统计（本次改版）

- `GET /api/v1/stats/period?type=week&anchor=2026-11-18`：周/月/年的行为聚合。
  - 行为按 `behavior_key` 聚合（去空白、大小写合并；为空退回 title）。
  - 每个行为带 `by_time_of_day`（上午/下午/晚上/夜里/未注明，各含 did/did_not 次数与时长）和 8 期趋势（年 5 期）。
  - `anchor` 归一：week→周一、month→月首、year→年首；`end` 为闭区间。
- `GET /api/v1/stats/day` 的 `timeline` 增加 `entry_id / raw_text / input_at / outcomes / time_precision / time_of_day`；
  新增 `pending_entries`：当天记录、失败或 parsed 且没有**未删除**活动的条目（不设上限，`input_at` 升序，parsing 不入列）。

## M4 账号与总结

新增环境变量（示例见 `.env.example`）：

```bash
RESEND_API_KEY=
MAIL_FROM=no-reply@example.com
APP_BASE_URL=http://127.0.0.1:8000
RATE_LIMIT_ENABLED=true
RATE_LIMIT_AUTH_PER_MINUTE=10
RATE_LIMIT_ENTRIES_PER_MINUTE=30
RATE_LIMIT_SUMMARIES_PER_MINUTE=10
```

### 总结

| 端点 | 说明 |
| --- | --- |
| `POST /api/v1/summaries/generate` | 生成或复用总结，body：`{"period_type": "day\|week\|month", "period_start": "YYYY-MM-DD", "force": false}` |
| `GET /api/v1/summaries?period_type=week&period_start=2026-11-16` | 读取已生成的总结；还没生成过返回 404 `NOT_FOUND` |

- 周期内活动少于 2 条时返回 422 `INSUFFICIENT_DATA`，**不会调用模型**（week 按
  `period_start` 所在自然周统计、month 按自然月统计；缓存键仍是请求里传的 `period_start`）。
- 结果按 `(period_type, period_start)` 缓存：活动没变化时重复调用直接返回缓存，不重复计费；
  `force: true` 强制重新生成。
- 总结生成后活动又被修改时，`stale: true`（内容仍是旧的），再次调用 generate 即可刷新。
- 模型调用失败（含没配 `LLM_API_KEY`）返回 502 `SUMMARY_FAILED`。
- 响应字段：`period_type / period_start / content / model / generated_at / stale`。

### 复盘（本次改版）

- `POST /api/v1/summaries/generate` 与 `GET /api/v1/summaries` 增加 `sections`：
  `【上期对照】【本期事实】【正负模式】【建议】【下期观察】`；旧总结没有标题时返回 `sections=[]`，客户端按纯文本显示。
- 复盘输入包含行为聚合（top 20，含全部时段的 did/did_not/时长）、最近 30 条活动（按时间倒序，含本地时间/效果/上下文/标签）、上期同周期复盘原文（≤800 字）。
- 提示词版本：解析 `m2-v4`，复盘 `m4-v2`；内容要求 ≥80 字。

### 邮箱验证

| 端点 | 说明 |
| --- | --- |
| `POST /api/v1/auth/verify-email` | body `{"token": "..."}`，验证成功 202 `{"status": "verified"}` |
| `POST /api/v1/auth/resend-verification` | 需登录，重发验证邮件，202 `{"status": "sent"}` |

- 注册成功后自动发验证邮件，token 24 小时有效且只能用一次；重发会签发新 token。
- token 无效/过期/已用返回 400 `INVALID_TOKEN`。
- **没有 `RESEND_API_KEY` 时注册不会真的发信**：发信异常被忽略，注册接口照常返回 201
  （验证/重发接口本身也可用，只是收不到邮件）。配好 key 后用真实邮箱即可走通。

### 忘记 / 重置密码

| 端点 | 说明 |
| --- | --- |
| `POST /api/v1/auth/forgot-password` | body `{"email": "..."}`，恒返回 202 `{"status": "accepted"}` |
| `POST /api/v1/auth/reset-password` | body `{"token": "...", "new_password": "..."}`，成功 202 `{"status": "reset"}` |

- 忘记密码**无论邮箱是否存在都返回 202**（避免泄露账号是否存在），只有存在的账号才发信；
  重置链接 1 小时有效且只能用一次。
- token 无效/过期/已用返回 400 `INVALID_TOKEN`。
- 重置成功后该用户**所有 refresh token 立即失效**（其他设备需要重新登录）。

### 会话管理

| 端点 | 说明 |
| --- | --- |
| `GET /api/v1/sessions` | 当前用户的活跃设备会话，按 refresh token family 聚合，返回 `items[].family_id / created_at / tokens` |
| `DELETE /api/v1/sessions/{family_id}` | 退出指定设备（撤销该 family 的全部 token），204 |

- 会话不存在或不属于当前用户时返回 404 `NOT_FOUND`（不泄露他人会话是否存在）。

### 导出与注销

- `GET /api/v1/export`：导出当前用户全部数据（JSON），含 `exported_at`、`user`、
  `entries`（每条内嵌 `activities`）和 `summaries`；软删除的条目/活动不导出。
- `DELETE /api/v1/me`：注销账号，**请求体必须带 `{"password": "..."}`**；
  密码错误 400 `INVALID_PASSWORD`，成功 204。条目/活动/总结/refresh token 由外键级联删除，
  注销后无法再用原账号登录。

### 限流

- 按客户端 IP（优先取 `X-Forwarded-For` 第一跳，否则用连接 IP）的 60 秒滑动窗口：
  `/api/v1/auth/*` 默认 10 次/分钟，`/api/v1/entries*` 默认 30 次/分钟，
  `/api/v1/summaries*` 默认 10 次/分钟（生成总结要调模型，单独限额）。
- 只有直连方 IP 命中 `TRUSTED_PROXIES`（逗号分隔，支持 `IP` 或 CIDR，如 `172.16.0.0/12`）
  时才采信 `X-Forwarded-For`，否则任何人都能伪造来源绕过限流；单 IP 部署默认留空。
- 超限返回 429 `RATE_LIMITED`，并带 `Retry-After: 60`。
- 计数保存在进程内存里（多 worker 各自计数）；`RATE_LIMIT_ENABLED=false` 可整体关闭，
  测试里默认关闭，本地想复现 429 再打开。

### 请求 ID 与日志

- 每个响应都带 `X-Request-ID`：请求头里有 `X-Request-ID` 就原样回显，否则生成随机 hex。
- 访问日志形如 `POST /api/v1/auth/login 200 12.3ms request_id=...`，**不记录请求体**
  （密码等不会落到日志里）；级别由 `LOG_LEVEL` 控制。

### 测试与实际依赖

- 测试用 `FakeMailer`（记录发出的邮件，并从邮件正文里取 token）和 `FakeLlm`
  （按预设顺序返回 JSON）通过 FastAPI dependency override 注入，所以 `uv run pytest -q`
  不需要 Resend 或 LLM 的真实 key。
- 真实运行时需要：`RESEND_API_KEY` + `MAIL_FROM`（发验证/重置邮件）、
  `LLM_API_KEY`（生成总结与解析条目；总结缺 key 时 generate 返回 502）。

## 当前范围（M4）

- 注册 / 登录 / 刷新 / 登出 / 当前用户
- 邮箱验证 / 重发验证邮件、忘记密码 / 重置密码
- 条目创建（LLM 解析为结构化活动）、按日期查询、详情、编辑、删除
- 条目重解析 `POST /entries/{id}/reparse`
- 日/周/月统计（分类、情绪、自律/未完成、同行为对比、Top 标签、倾向分布、上一周期对比）
- 日/周/月 AI 总结（生成 + 读取 + 缓存）
- 活动手动增删改（If-Match 乐观锁）
- 设备会话列表 / 退出设备、JSON 导出、注销账号
- 认证与条目接口限流、`X-Request-ID` 与访问日志


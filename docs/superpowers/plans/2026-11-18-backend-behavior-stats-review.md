# 后端：行为统计与结构化复盘 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** 为「今日页 / 统计页 / 复盘」提供后端数据：按时间归属的日视图、按行为聚合的周期统计（含时段分布与 8 期趋势）、以及带五段结构和上期对照的复盘。

**Architecture:** 不新增表、不写迁移。新增只读 `/stats/period`（week / month / year），扩展 `/stats/day` 的 timeline 与 pending_entries；在现有 `stats.py` 上增加时段/行为聚合/周期边界工具；复盘继续写 `summaries.content`，服务端解析成 `sections` 返回。提示词从 `m2-v3` 升到 `m2-v4`、`m4-v1` 升到 `m4-v2`。

**Tech Stack:** Python 3.12+ / FastAPI / SQLAlchemy 2 async / PostgreSQL 16 / pytest / uv。

**Spec:** `docs/superpowers/specs/2026-11-18-stats-and-today-redesign.md`（v1.1）。本计划只覆盖后端；客户端计划单独一份，在后端 API 落地后编写/执行。

---

## 0. 前置

```bash
cd deploy
docker compose up -d db

cd ../backend
cp .env.example .env        # 若不存在
uv sync
uv run alembic upgrade head
uv run pytest -q            # 基线应全绿
```

- 测试库固定为 `record_test`，`tests/conftest.py` 会 drop schema 后跑迁移；不要指向非 `_test` 库。
- 所有命令都在 `backend/` 下执行。
- 每个 Task 结束提交一次；提交信息用 `feat(stats): …` / `feat(parse): …` / `test(stats): …`。

---

## 文件结构

| 文件 | 变更 |
| --- | --- |
| `app/services/prompt.py` | 规则 4、`PROMPT_VERSION=m2-v4` |
| `app/services/parser.py` | 解析后 `unknown`→`minute` 归一 |
| `app/services/stats.py` | `time_slot`、`group_by_behavior`、`period_bounds`、`shift_period`、`trend_period_starts`、`period_start_of`、`date_range_utc` |
| `app/schemas/stats.py` | `TimeOfDayCount`、`BehaviorStat`、`TrendPoint`、`PeriodStats`；扩展 `PeriodSummary`、`ActivityBrief`、`DayStats` |
| `app/api/stats.py` | 扩展 `/day`；新增 `/period` |
| `app/services/summaries.py` | `m4-v2` 提示词、行为/最近 30/上期复盘输入、`split_sections` |
| `app/schemas/summary.py` | `SummarySection`、`SummaryOut.sections` |
| `app/api/summaries.py` | 响应带 `sections` |
| `tests/…` | 新增/更新见各 Task |
| `README.md` | 新接口与复盘说明 |

---

## Task 1: 解析默认时间（`m2-v4`）

**Files:**
- Modify: `backend/app/services/prompt.py`
- Modify: `backend/app/services/parser.py`
- Create: `backend/tests/test_parser_time_default.py`
- Modify: `backend/tests/test_prompt.py`

- [x] **Step 1: 写失败测试**

`backend/tests/test_parser_time_default.py`：

```python
from datetime import datetime, timedelta, timezone

from app.services.parser import parse_text


class _User:
    timezone = "Asia/Shanghai"


def _payload(occurred_at: datetime, *, precision: str = "period", tod: str = "unknown"):
    return {
        "activities": [
            {
                "occurred_at": occurred_at.isoformat(),
                "time_precision": precision,
                "time_of_day": tod,
                "title": "壶铃",
                "category": "运动",
                "duration_minutes": 10,
            }
        ]
    }


async def test_unknown_near_now_becomes_minute(fake_llm):
    now = datetime.now(timezone.utc)
    fake_llm.responses = [_payload(now)]
    activities = await parse_text(fake_llm, "做了十分钟的壶铃锻炼", _User(), now)
    assert activities[0]["time_precision"] == "minute"
    assert activities[0]["time_of_day"] == "exact"
    assert activities[0]["occurred_at"] == now


async def test_unknown_old_time_is_kept(fake_llm):
    now = datetime.now(timezone.utc)
    old = now - timedelta(hours=5)
    fake_llm.responses = [_payload(old)]
    activities = await parse_text(fake_llm, "上午做了十分钟壶铃", _User(), now)
    assert activities[0]["time_precision"] == "period"
    assert activities[0]["time_of_day"] == "unknown"
```

`backend/tests/test_prompt.py` 把版本断言改成 `m2-v4`，并在规则断言里加 `"刚刚"`：

```python
def test_prompt_version_is_stable():
    assert prompt.PROMPT_VERSION == "m2-v4"
```

- [x] **Step 2: 运行确认失败**

```bash
uv run pytest tests/test_parser_time_default.py tests/test_prompt.py -v
```

Expected: 新版测试失败（`time_precision == "period"` / 版本仍是 `m2-v3`）。

- [x] **Step 3: 实现解析后归一**

`app/services/parser.py` 增加：

```python
def _normalize_near_now(activity: dict, now: datetime) -> dict:
    """模型把「刚刚」标成 unknown 时，按当前时间落到分钟精度。"""
    if activity.get("time_of_day") != "unknown":
        return activity
    if activity.get("time_precision") == "day":
        return activity  # 整天记录不改成具体时刻
    occurred_at = activity.get("occurred_at")
    if not isinstance(occurred_at, datetime):
        return activity
    if abs((occurred_at - now).total_seconds()) <= 300:
        activity["occurred_at"] = now
        activity["time_precision"] = "minute"
        activity["time_of_day"] = "exact"
    return activity
```

把 `parse_text` 的返回改成：

```python
return [_normalize_near_now(activity.model_dump(), now) for activity in result.activities]
```

- [x] **Step 4: 更新提示词规则 4 与版本**

`app/services/prompt.py`：

- `PROMPT_VERSION = "m2-v4"`。
- 规则 4 改为：

> 时间：明确钟点（10 点、10:20）→ minute + exact；「10 点左右」→ hour + exact；相对时间（刚刚、刚才、N 分钟前、N 小时前）→ minute + exact，occurred_at 取当前时间减 N；只有时段（早上/上午/下午/晚上/夜里）→ period 且 occurred_at 取时段中点（08:00/14:00/19:00/23:00），time_of_day 对应；只有日期时，行为覆盖一整天（在家待了一天/一整天没出门）→ day 取当天 12:00，今天且没有更细时间 → 视为刚刚完成（minute + exact + 当前时间），昨天/更早 → day 且取当天 12:00；完全没有时间词 → 视为刚刚完成（minute + exact + 当前时间）。occurred_at 必须带时区偏移。

- [x] **Step 5: 运行确认通过**

```bash
uv run pytest tests/test_parser_time_default.py tests/test_prompt.py tests/test_parser.py -v
```

Expected: 全部 PASS。

- [x] **Step 6: 提交**

```bash
git add app/services/prompt.py app/services/parser.py tests/test_parser_time_default.py tests/test_prompt.py
git commit -m "feat(parse): default unstated time to now at minute precision (m2-v4)"
```

---

## Task 2: 时段与行为聚合

**Files:**
- Modify: `backend/app/services/stats.py`
- Create: `backend/tests/test_stats_behaviors.py`

- [x] **Step 1: 写失败测试**

`backend/tests/test_stats_behaviors.py`：

```python
from dataclasses import dataclass
from datetime import datetime, timezone

from app.services import stats


@dataclass
class _Activity:
    id: str
    occurred_at: datetime
    title: str
    category: str
    behavior_kind: str = "did"
    behavior_key: str | None = None
    duration_minutes: int | None = None
    time_of_day: str = "unknown"
    time_precision: str = "period"


def _at(hour: int, minute: int = 0) -> datetime:
    return datetime(2026, 11, 16, hour, minute, tzinfo=timezone.utc)


def test_time_slot_uses_explicit_period():
    activity = _Activity("a", _at(1), "跑步", "运动", time_of_day="morning")
    assert stats.time_slot(activity, "Asia/Shanghai") == "morning"


def test_time_slot_derives_from_local_hour():
    # UTC 14:30 = 上海 22:30
    activity = _Activity("a", _at(14, 30), "刷短视频", "休息娱乐", time_of_day="exact")
    assert stats.time_slot(activity, "Asia/Shanghai") == "evening"


def test_time_slot_day_precision_is_unknown():
    # 上海 12:00：若走小时归组会是 afternoon，只有 day 分支能返回 unknown
    activity = _Activity(
        "a", _at(4), "待了一天", "生活", time_of_day="exact", time_precision="day"
    )
    assert stats.time_slot(activity, "Asia/Shanghai") == "unknown"


def test_group_by_behavior_counts_slots_and_duration():
    items = [
        _Activity(
            "a", _at(14, 30), "刷短视频", "休息娱乐",
            behavior_key="刷短视频", duration_minutes=120, time_of_day="exact",
        ),
        _Activity(
            "b", _at(14, 45), "刷短视频", "休息娱乐",
            behavior_key="刷短视频", duration_minutes=60, time_of_day="exact",
        ),
        _Activity(
            "c", _at(1, 0), "刷短视频", "休息娱乐",
            behavior_key="刷短视频", duration_minutes=30, time_of_day="morning",
        ),
        _Activity(
            "d", _at(2, 0), "没玩手机", "休息娱乐",
            behavior_kind="did_not", behavior_key="玩手机", duration_minutes=45,
            time_of_day="morning",
        ),
    ]
    groups = stats.group_by_behavior(items, "Asia/Shanghai")

    video = groups["刷短视频"]
    assert video["did_count"] == 3
    assert video["did_not_count"] == 0
    assert video["duration_minutes"] == 210
    assert video["category"] == "休息娱乐"
    assert video["by_time_of_day"]["evening"] == {
        "did_count": 2,
        "did_not_count": 0,
        "duration_minutes": 180,
    }
    assert video["by_time_of_day"]["morning"]["duration_minutes"] == 30

    phone = groups["玩手机"]
    assert phone["did_not_count"] == 1
    assert phone["duration_minutes"] == 0
    assert phone["by_time_of_day"]["morning"]["did_not_count"] == 1
    assert phone["by_time_of_day"]["morning"]["duration_minutes"] == 0


def test_group_by_behavior_falls_back_to_title_and_keeps_latest():
    items = [
        _Activity("a", _at(1), "练演讲", "学习", duration_minutes=10),
        _Activity("b", _at(2), "练演讲", "学习", duration_minutes=20),
    ]
    group = stats.group_by_behavior(items, "Asia/Shanghai")["练演讲"]
    assert group["did_count"] == 2
    assert group["duration_minutes"] == 30
    assert group["last_occurred_at"] == _at(2)
```

- [x] **Step 2: 运行确认失败**

```bash
uv run pytest tests/test_stats_behaviors.py -v
```

Expected: `AttributeError: module 'app.services.stats' has no attribute 'time_slot'`。

- [x] **Step 3: 实现**

`app/services/stats.py` 增加（放在 `local_date` 之后）：

```python
TIME_SLOTS = ("morning", "afternoon", "evening", "night", "unknown")
EXPLICIT_TIME_SLOTS = frozenset(TIME_SLOTS[:-1])
SLOT_LABELS = {
    "morning": "上午",
    "afternoon": "下午",
    "evening": "晚上",
    "night": "夜里",
    "unknown": "未注明",
}


def behavior_group_key(activity: Activity) -> str:
    """归一化行为键：behavior_key 去空白；为空退回 title；大小写合并。"""
    name = (activity.behavior_key or "").strip() or activity.title.strip()
    return name.casefold() or "未命名"


def time_slot(activity: Activity, timezone_name: str) -> str:
    if activity.time_of_day in EXPLICIT_TIME_SLOTS:
        return activity.time_of_day
    if activity.time_of_day == "unknown" or activity.time_precision == "day":
        return "unknown"
    hour = activity.occurred_at.astimezone(ZoneInfo(timezone_name)).hour
    if 5 <= hour < 12:
        return "morning"
    if 12 <= hour < 18:
        return "afternoon"
    if 18 <= hour < 23:
        return "evening"
    return "night"


def _empty_slot() -> dict[str, int]:
    return {"did_count": 0, "did_not_count": 0, "duration_minutes": 0}


def group_by_behavior(activities: list[Activity], timezone_name: str) -> dict[str, dict]:
    """按归一化行为键聚合，返回 {key: 统计}。"""
    groups: dict[str, dict] = {}
    categories: dict[str, Counter] = {}

    for activity in activities:
        key = behavior_group_key(activity)
        group = groups.get(key)
        if group is None:
            group = groups[key] = {
                "behavior_key": key,
                "did_count": 0,
                "did_not_count": 0,
                "duration_minutes": 0,
                "by_time_of_day": {slot: _empty_slot() for slot in TIME_SLOTS},
                "last_occurred_at": None,
            }
        slot = time_slot(activity, timezone_name)
        bucket = group["by_time_of_day"][slot]
        duration = activity.duration_minutes or 0

        if activity.behavior_kind == "did":
            group["did_count"] += 1
            group["duration_minutes"] += duration
            bucket["did_count"] += 1
            bucket["duration_minutes"] += duration
        else:
            group["did_not_count"] += 1
            bucket["did_not_count"] += 1

        if group["last_occurred_at"] is None or activity.occurred_at > group["last_occurred_at"]:
            group["last_occurred_at"] = activity.occurred_at

        counts = categories.get(key)
        if counts is None:
            counts = categories[key] = Counter()
        counts[activity.category] += 1

    for key, group in groups.items():
        # 次数最多的分类；并列取字典序最小
        group["category"] = min(
            categories[key].items(), key=lambda item: (-item[1], item[0])
        )[0]

    return groups
```

- [x] **Step 4: 运行确认通过**

```bash
uv run pytest tests/test_stats_behaviors.py -v
```

Expected: 全部 PASS。

- [x] **Step 5: 提交**

```bash
git add app/services/stats.py tests/test_stats_behaviors.py
git commit -m "feat(stats): aggregate behaviors with time-of-day distribution"
```

---

## Task 3: 周期边界与趋势索引

**Files:**
- Modify: `backend/app/services/stats.py`
- Create: `backend/tests/test_stats_period_bounds.py`

- [x] **Step 1: 写失败测试**

```python
from datetime import date

from app.services import stats


def test_week_bounds_and_previous():
    start, end, prev_start, prev_end = stats.period_bounds("week", date(2026, 11, 18))
    assert (start, end) == (date(2026, 11, 16), date(2026, 11, 22))
    assert (prev_start, prev_end) == (date(2026, 11, 9), date(2026, 11, 15))


def test_month_bounds_previous_and_january():
    start, end, prev_start, prev_end = stats.period_bounds("month", date(2026, 1, 15))
    assert (start, end) == (date(2026, 1, 1), date(2026, 1, 31))
    assert (prev_start, prev_end) == (date(2025, 12, 1), date(2025, 12, 31))


def test_year_bounds():
    start, end, prev_start, prev_end = stats.period_bounds("year", date(2026, 6, 1))
    assert (start, end) == (date(2026, 1, 1), date(2026, 12, 31))
    assert (prev_start, prev_end) == (date(2025, 1, 1), date(2025, 12, 31))


def test_trend_starts_for_week_and_year():
    weeks = stats.trend_period_starts("week", date(2026, 11, 16))
    assert len(weeks) == 8
    assert weeks[0] == date(2026, 9, 28)
    assert weeks[-1] == date(2026, 11, 16)

    years = stats.trend_period_starts("year", date(2026, 1, 1))
    assert years == [date(2022, 1, 1), date(2023, 1, 1), date(2024, 1, 1), date(2025, 1, 1), date(2026, 1, 1)]


def test_date_range_utc_is_inclusive_of_end_date():
    start, end = stats.date_range_utc(date(2026, 11, 16), date(2026, 11, 16), "Asia/Shanghai")
    assert start.isoformat() == "2026-11-15T16:00:00+00:00"
    assert end.isoformat() == "2026-11-16T16:00:00+00:00"
```

- [x] **Step 2: 运行确认失败**

```bash
uv run pytest tests/test_stats_period_bounds.py -v
```

Expected: `AttributeError` for `period_bounds`。

- [x] **Step 3: 实现**

```python
TREND_PERIODS = {"week": 8, "month": 8, "year": 5}


def period_start_of(period_type: str, day: date) -> date:
    if period_type == "week":
        return day - timedelta(days=day.weekday())
    if period_type == "month":
        return day.replace(day=1)
    return date(day.year, 1, 1)


def shift_period(period_type: str, start: date, delta: int) -> date:
    if period_type == "week":
        return start + timedelta(weeks=delta)
    if period_type == "month":
        index = start.year * 12 + (start.month - 1) + delta
        return date(index // 12, index % 12 + 1, 1)
    return date(start.year + delta, 1, 1)


def period_bounds(period_type: str, anchor: date) -> tuple[date, date, date, date]:
    """返回 (start, end, previous_start, previous_end)，end 为闭区间。"""
    start = period_start_of(period_type, anchor)
    if period_type == "week":
        end = start + timedelta(days=6)
    elif period_type == "month":
        end = shift_period("month", start, 1) - timedelta(days=1)
    else:
        end = date(start.year, 12, 31)
    previous_start = shift_period(period_type, start, -1)
    previous_end = start - timedelta(days=1)
    return start, end, previous_start, previous_end


def trend_period_starts(period_type: str, start: date) -> list[date]:
    count = TREND_PERIODS[period_type]
    return [shift_period(period_type, start, -offset) for offset in range(count - 1, -1, -1)]


def date_range_utc(start_date: date, end_date: date, timezone_name: str) -> tuple[datetime, datetime]:
    """日期闭区间 → UTC 半开区间。"""
    start = day_bounds_utc(start_date, timezone_name)[0]
    end = day_bounds_utc(end_date + timedelta(days=1), timezone_name)[0]
    return start, end
```

- [x] **Step 4: 运行确认通过**

```bash
uv run pytest tests/test_stats_period_bounds.py -v
```

Expected: 全部 PASS。

- [x] **Step 5: 提交**

```bash
git add app/services/stats.py tests/test_stats_period_bounds.py
git commit -m "feat(stats): add period bounds and trend windows"
```

---

## Task 4: `/stats/period` 接口

**Files:**
- Modify: `backend/app/schemas/stats.py`
- Modify: `backend/app/api/stats.py`
- Create: `backend/tests/test_stats_period.py`

- [x] **Step 1: 写失败测试**

`backend/tests/test_stats_period.py`（复用 `_register` / `_seed`，`_seed` 需要支持 `time_of_day`、`time_precision`、`behavior_key`）：

```python
import uuid
from datetime import datetime, timedelta, timezone

from httpx import AsyncClient

from app.db import SessionLocal
from app.models.activity import Activity
from app.models.entry import Entry


async def _register(client: AsyncClient) -> tuple[str, str]:
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "secret123"},
    )
    body = resp.json()
    return body["access_token"], body["user"]["id"]


async def _seed(
    user_id: str,
    occurred_at: datetime,
    *,
    title: str = "活动",
    category: str = "其他",
    behavior_kind: str = "did",
    behavior_key: str | None = None,
    duration_minutes: int | None = None,
    time_of_day: str = "unknown",
    time_precision: str = "period",
) -> None:
    async with SessionLocal() as session:
        entry = Entry(
            user_id=uuid.UUID(user_id),
            raw_text="测试",
            request_id=uuid.uuid4().hex,
            input_at=occurred_at,
            status="parsed",
        )
        session.add(entry)
        await session.flush()
        session.add(
            Activity(
                entry_id=entry.id,
                user_id=uuid.UUID(user_id),
                occurred_at=occurred_at,
                title=title,
                category=category,
                behavior_kind=behavior_kind,
                behavior_key=behavior_key,
                duration_minutes=duration_minutes,
                time_of_day=time_of_day,
                time_precision=time_precision,
            )
        )
        await session.commit()


def _utc(day: int, hour: int, minute: int = 0) -> datetime:
    return datetime(2026, 11, day, hour, minute, tzinfo=timezone.utc)


async def test_week_period_aggregates_behaviors_and_trend(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}

    # 本周：周一 22:30 本地 = 14:30 UTC
    await _seed(
        user_id, _utc(16, 14, 30), title="刷短视频", category="休息娱乐",
        behavior_key="刷短视频", duration_minutes=120, time_of_day="exact", time_precision="minute",
    )
    await _seed(
        user_id, _utc(17, 14, 0), title="刷短视频", category="休息娱乐",
        behavior_key="刷短视频", duration_minutes=60, time_of_day="exact", time_precision="minute",
    )
    await _seed(
        user_id, _utc(18, 1, 0), title="跑步", category="运动",
        behavior_key="跑步", duration_minutes=30, time_of_day="morning",
    )
    # 上周：同行为 1 次
    await _seed(
        user_id, _utc(9, 14, 30), title="刷短视频", category="休息娱乐",
        behavior_key="刷短视频", duration_minutes=90, time_of_day="evening",
    )

    resp = await client.get(
        "/api/v1/stats/period?type=week&anchor=2026-11-18", headers=headers
    )
    assert resp.status_code == 200, resp.text
    body = resp.json()
    assert body["start"] == "2026-11-16"
    assert body["end"] == "2026-11-22"
    assert body["previous_start"] == "2026-11-09"

    video = {item["behavior_key"]: item for item in body["behaviors"]}["刷短视频"]
    assert video["did_count"] == 2
    assert video["duration_minutes"] == 180
    assert video["previous_did_count"] == 1
    assert video["by_time_of_day"]["evening"]["did_count"] == 2
    assert len(video["trend"]) == 8
    assert video["trend"][-1]["period_start"] == "2026-11-16"
    assert video["trend"][-1]["did_count"] == 2

    assert body["summary"]["did_count"] == 3
    assert body["summary"]["total_duration_minutes"] == 210
    assert body["previous"]["did_count"] == 1


async def test_month_and_year_normalize_anchor(client: AsyncClient):
    token, _ = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}

    month = await client.get(
        "/api/v1/stats/period?type=month&anchor=2026-11-18", headers=headers
    )
    assert month.status_code == 200
    assert month.json()["start"] == "2026-11-01"
    assert month.json()["end"] == "2026-11-30"

    year = await client.get(
        "/api/v1/stats/period?type=year&anchor=2026-11-18", headers=headers
    )
    assert year.status_code == 200
    assert year.json()["start"] == "2026-01-01"
    assert year.json()["end"] == "2026-12-31"


async def test_period_rejects_bad_type_and_requires_auth(client: AsyncClient):
    assert (
        await client.get("/api/v1/stats/period?type=week&anchor=2026-11-18")
    ).status_code == 401
    token, _ = await _register(client)
    resp = await client.get(
        "/api/v1/stats/period?type=day&anchor=2026-11-18",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert resp.status_code == 422


async def test_period_is_user_scoped(client: AsyncClient):
    token_a, user_a = await _register(client)
    token_b, user_b = await _register(client)
    await _seed(user_a, _utc(16, 2), title="跑步", behavior_key="跑步", category="运动")
    await _seed(user_b, _utc(16, 3), title="开会", behavior_key="开会", category="工作")

    body = (
        await client.get(
            "/api/v1/stats/period?type=week&anchor=2026-11-16",
            headers={"Authorization": f"Bearer {token_a}"},
        )
    ).json()
    assert [item["behavior_key"] for item in body["behaviors"]] == ["跑步"]
```

- [x] **Step 2: 运行确认失败**

```bash
uv run pytest tests/test_stats_period.py -v
```

Expected: 404（路由不存在）。

- [x] **Step 3: 扩展 schema**

`app/schemas/stats.py`：

```python
from typing import Literal


class TimeOfDayCount(BaseModel):
    did_count: int
    did_not_count: int
    duration_minutes: int


class PeriodSummary(BaseModel):
    did_count: int
    did_not_count: int = 0
    total_duration_minutes: int
    mood_average: float | None
    self_control_count: int
    missed_count: int
    self_control_rate: float | None = None


class TrendPoint(BaseModel):
    period_start: date
    did_count: int
    did_not_count: int
    duration_minutes: int


class BehaviorStat(BaseModel):
    behavior_key: str
    category: str
    did_count: int
    did_not_count: int
    duration_minutes: int
    previous_did_count: int
    previous_did_not_count: int
    previous_duration_minutes: int
    last_occurred_at: datetime | None
    by_time_of_day: dict[str, TimeOfDayCount]
    trend: list[TrendPoint]


class PeriodStats(BaseModel):
    type: Literal["week", "month", "year"]
    anchor: date
    start: date
    end: date
    previous_start: date
    previous_end: date
    summary: PeriodSummary
    previous: PeriodSummary
    behaviors: list[BehaviorStat]
```

> 注意：旧 `WeekStats.previous` 也用 `PeriodSummary`；新字段有默认值，旧响应兼容。旧测试若断言完整 dict，需要补上新字段（默认值）。

- [x] **Step 4: 实现路由**

`app/api/stats.py` 增加：

```python
from typing import Literal

from app.schemas.stats import (
    BehaviorStat,
    DayStats,
    PeriodStats,
    PeriodSummary,
    TrendPoint,
)


def _summary(activities) -> PeriodSummary:
    did = [item for item in activities if item.behavior_kind == "did"]
    aggregated = stats.aggregate(activities)
    return PeriodSummary(
        did_count=len(did),
        did_not_count=sum(1 for item in activities if item.behavior_kind == "did_not"),
        total_duration_minutes=sum(item.duration_minutes or 0 for item in did),
        self_control_count=aggregated["self_control_count"],
        missed_count=aggregated["missed_count"],
        self_control_rate=aggregated["self_control_rate"],
        mood_average=aggregated["mood_average"],
    )


@router.get("/period", response_model=PeriodStats)
async def period_stats(
    period_type: Literal["week", "month", "year"] = Query(alias="type"),
    anchor: date = Query(),
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> PeriodStats:
    start_date, end_date, previous_start_date, previous_end_date = stats.period_bounds(
        period_type, anchor
    )
    trend_starts = stats.trend_period_starts(period_type, start_date)
    current_start, current_end = stats.date_range_utc(start_date, end_date, user.timezone)
    previous_start, previous_end = stats.date_range_utc(
        previous_start_date, previous_end_date, user.timezone
    )
    trend_start, _ = stats.date_range_utc(trend_starts[0], trend_starts[0], user.timezone)

    activities = await stats.fetch_activities(session, user, trend_start, current_end)
    current = [item for item in activities if current_start <= item.occurred_at < current_end]
    previous = [item for item in activities if previous_start <= item.occurred_at < previous_end]

    current_groups = stats.group_by_behavior(current, user.timezone)
    previous_groups = stats.group_by_behavior(previous, user.timezone)

    trend_counts: dict[tuple[str, date], dict] = {}
    for activity in activities:
        local = stats.local_date(activity.occurred_at, user.timezone)
        period_start = stats.period_start_of(period_type, local)
        if period_start not in trend_starts:
            continue
        key = stats.behavior_group_key(activity)
        bucket = trend_counts.setdefault(
            (key, period_start),
            {"did_count": 0, "did_not_count": 0, "duration_minutes": 0},
        )
        if activity.behavior_kind == "did":
            bucket["did_count"] += 1
            bucket["duration_minutes"] += activity.duration_minutes or 0
        else:
            bucket["did_not_count"] += 1

    behaviors: list[BehaviorStat] = []
    for key, group in current_groups.items():
        previous_group = previous_groups.get(key)
        behaviors.append(
            BehaviorStat(
                behavior_key=key,
                category=group["category"],
                did_count=group["did_count"],
                did_not_count=group["did_not_count"],
                duration_minutes=group["duration_minutes"],
                previous_did_count=previous_group["did_count"] if previous_group else 0,
                previous_did_not_count=previous_group["did_not_count"] if previous_group else 0,
                previous_duration_minutes=previous_group["duration_minutes"] if previous_group else 0,
                last_occurred_at=group["last_occurred_at"],
                by_time_of_day=group["by_time_of_day"],
                trend=[
                    TrendPoint(
                        period_start=period_start,
                        **trend_counts.get(
                            (key, period_start),
                            {"did_count": 0, "did_not_count": 0, "duration_minutes": 0},
                        ),
                    )
                    for period_start in trend_starts
                ],
            )
        )

    behaviors.sort(
        key=lambda item: (
            -(item.did_count + item.did_not_count),
            -item.duration_minutes,
            item.behavior_key,
        )
    )

    return PeriodStats(
        type=period_type,
        anchor=anchor,
        start=start_date,
        end=end_date,
        previous_start=previous_start_date,
        previous_end=previous_end_date,
        summary=_summary(current),
        previous=_summary(previous),
        behaviors=behaviors[:100],
    )
```

- [x] **Step 5: 运行确认通过**

```bash
uv run pytest tests/test_stats_period.py -v
```

Expected: 全部 PASS。

- [x] **Step 6: 提交**

```bash
git add app/schemas/stats.py app/api/stats.py tests/test_stats_period.py
git commit -m "feat(stats): add period endpoint with behavior trends"
```

---

## Task 5: 扩展 `/stats/day`（活动时间线 + 待解析）

**Files:**
- Modify: `backend/app/schemas/stats.py`
- Modify: `backend/app/services/stats.py`（`fetch_activities` 加 `selectinload`）
- Modify: `backend/app/services/entries.py`（新增 `list_pending_entries_for_day`）
- Modify: `backend/app/api/stats.py`
- Create: `backend/tests/test_stats_day_view.py`

- [x] **Step 1: 写失败测试**

```python
import uuid
from datetime import datetime, timezone

from httpx import AsyncClient

from app.db import SessionLocal
from app.models.activity import Activity
from app.models.entry import Entry


async def _register(client: AsyncClient) -> tuple[str, str]:
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "secret123"},
    )
    body = resp.json()
    return body["access_token"], body["user"]["id"]


async def _seed_entry(
    user_id: str,
    *,
    input_at: datetime,
    status: str = "parsed",
    raw_text: str = "测试",
    activity: dict | None = None,
) -> None:
    async with SessionLocal() as session:
        entry = Entry(
            user_id=uuid.UUID(user_id),
            raw_text=raw_text,
            request_id=uuid.uuid4().hex,
            input_at=input_at,
            status=status,
        )
        session.add(entry)
        await session.flush()
        if activity is not None:
            session.add(
                Activity(
                    entry_id=entry.id,
                    user_id=uuid.UUID(user_id),
                    occurred_at=activity["occurred_at"],
                    title=activity.get("title", "跑步"),
                    category=activity.get("category", "运动"),
                    behavior_kind=activity.get("behavior_kind", "did"),
                    behavior_key=activity.get("behavior_key", "跑步"),
                    duration_minutes=activity.get("duration_minutes", 30),
                    outcomes=activity.get("outcomes", []),
                    time_of_day=activity.get("time_of_day", "morning"),
                    time_precision=activity.get("time_precision", "period"),
                )
            )
        await session.commit()


async def test_day_timeline_has_entry_context_and_pending(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    today = datetime(2026, 11, 18, 2, 0, tzinfo=timezone.utc)  # 上海 10:00

    await _seed_entry(
        user_id,
        input_at=today,
        raw_text="今天上午跑了半小时，感觉很不错",
        activity={
            "occurred_at": today,
            "title": "跑步",
            "outcomes": ["感觉很不错"],
            "duration_minutes": 30,
        },
    )
    # 补记：今天记录，活动发生在昨天
    await _seed_entry(
        user_id,
        input_at=today,
        raw_text="昨天开会",
        activity={"occurred_at": today.replace(day=17), "title": "开会", "category": "工作"},
    )
    # 解析失败
    await _seed_entry(user_id, input_at=today, status="failed", raw_text="坏句子")
    # 解析成功但 0 活动（计划句）
    await _seed_entry(user_id, input_at=today, raw_text="明天打算跑步")
    # 并发解析中：不应出现在 pending
    await _seed_entry(user_id, input_at=today, status="parsing", raw_text="解析中")

    body = (
        await client.get("/api/v1/stats/day?date=2026-11-18", headers=headers)
    ).json()

    titles = [item["title"] for item in body["timeline"]]
    assert titles == ["跑步"]
    item = body["timeline"][0]
    assert item["entry_id"]
    assert item["raw_text"] == "今天上午跑了半小时，感觉很不错"
    assert item["input_at"].startswith("2026-11-18T02:00")
    assert item["time_precision"] == "period"
    assert item["time_of_day"] == "morning"
    assert item["outcomes"] == ["感觉很不错"]

    pending = {item["raw_text"]: item["status"] for item in body["pending_entries"]}
    assert pending == {"坏句子": "failed", "明天打算跑步": "parsed"}
    assert "解析中" not in pending
```

- [x] **Step 2: 运行确认失败**

```bash
uv run pytest tests/test_stats_day_view.py -v
```

Expected: `KeyError: 'entry_id'` 或 `pending_entries` 不存在。

- [x] **Step 3: 扩展 schema 与 service**

`app/schemas/stats.py`：

```python
class ActivityBrief(BaseModel):
    id: uuid.UUID
    entry_id: uuid.UUID
    occurred_at: datetime
    time_precision: str
    time_of_day: str
    title: str
    category: str
    behavior_kind: str
    duration_minutes: int | None
    outcomes: list[str]
    valence: str | None
    mood_score: int | None
    raw_text: str
    input_at: datetime


class PendingEntry(BaseModel):
    id: uuid.UUID
    raw_text: str
    input_at: datetime
    status: str
```

`DayStats` 加：

```python
    pending_entries: list[PendingEntry] = []
```

`app/services/stats.py` 的 `fetch_activities` 改为：

```python
from sqlalchemy.orm import selectinload

statement = (
    select(Activity)
    .options(selectinload(Activity.entry))
    .join(Entry, Entry.id == Activity.entry_id)
    ...
)
```

- [x] **Step 4: 更新 day 路由**

```python
from app.services import entries as entry_service


@router.get("/day", response_model=DayStats)
async def day_stats(...):
    start, end = stats.day_bounds_for(day, user.timezone)
    activities = await stats.fetch_activities(session, user, start, end)
    summary = stats.day_summary(activities)
    summary["date"] = day
    summary["timeline"] = [
        ActivityBrief(
            id=item.id,
            entry_id=item.entry_id,
            occurred_at=item.occurred_at,
            time_precision=item.time_precision,
            time_of_day=item.time_of_day,
            title=item.title,
            category=item.category,
            behavior_kind=item.behavior_kind,
            duration_minutes=item.duration_minutes,
            outcomes=item.outcomes,
            valence=item.valence,
            mood_score=item.mood_score,
            raw_text=item.entry.raw_text,
            input_at=item.entry.input_at,
        )
        for item in activities
    ]
    pending = await entry_service.list_pending_entries_for_day(session, user, day)
    summary["pending_entries"] = [
        PendingEntry(
            id=item.id,
            raw_text=item.raw_text,
            input_at=item.input_at,
            status=item.status,
        )
        for item in pending
    ]
    return DayStats(**summary)
```

> `list_pending_entries_for_day`（`services/entries.py`）用相关 `NOT EXISTS` 排除已软删的活动，且**不设上限**；对应 spec §7.1 的「没有任何未删除活动」。

- [x] **Step 5: 运行确认通过**

```bash
uv run pytest tests/test_stats_day_view.py tests/test_stats_api_day.py -v
```

Expected: 全部 PASS（旧 day 测试的 timeline 断言仍成立）。

- [x] **Step 6: 提交**

```bash
git add app/schemas/stats.py app/services/stats.py app/api/stats.py tests/test_stats_day_view.py
git commit -m "feat(stats): extend day view with timeline context and pending entries"
```

---

## Task 6: 复盘输入、五段提示词与 `sections`

**Files:**
- Modify: `backend/app/services/summaries.py`
- Modify: `backend/app/schemas/summary.py`
- Modify: `backend/app/api/summaries.py`
- Create: `backend/tests/test_summaries_review.py`
- Modify: `backend/tests/test_summaries.py`（如断言 payload，补新字段）

- [x] **Step 1: 写失败测试**

`backend/tests/test_summaries_review.py`：

```python
import uuid
from datetime import datetime, timedelta, timezone

from httpx import AsyncClient

from app.db import SessionLocal
from app.models.activity import Activity
from app.models.entry import Entry
from app.models.summary import Summary


async def _register(client: AsyncClient) -> tuple[str, str]:
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "secret123"},
    )
    body = resp.json()
    return body["access_token"], body["user"]["id"]


async def _seed_activity(user_id: str, occurred_at: datetime, title: str, **fields) -> None:
    async with SessionLocal() as session:
        entry = Entry(
            user_id=uuid.UUID(user_id),
            raw_text=f"原话：{title}",
            request_id=uuid.uuid4().hex,
            input_at=occurred_at,
            status="parsed",
        )
        session.add(entry)
        await session.flush()
        session.add(
            Activity(
                entry_id=entry.id,
                user_id=uuid.UUID(user_id),
                occurred_at=occurred_at,
                title=title,
                category=fields.get("category", "休息娱乐"),
                behavior_kind=fields.get("behavior_kind", "did"),
                behavior_key=fields.get("behavior_key", title),
                duration_minutes=fields.get("duration_minutes"),
                time_of_day=fields.get("time_of_day", "evening"),
                time_precision=fields.get("time_precision", "period"),
                detail=fields.get("detail"),
                tags=fields.get("tags", []),
            )
        )
        await session.commit()


async def _seed_previous_review(user_id: str, period_start: str, content: str) -> None:
    async with SessionLocal() as session:
        session.add(
            Summary(
                user_id=uuid.UUID(user_id),
                period_type="week",
                period_start=datetime.fromisoformat(period_start).date(),
                content=content,
                model="test",
                prompt_version="m4-v1",
            )
        )
        await session.commit()


FIVE_SECTIONS = """【上期对照】上期没有复盘，本期建立基线。
【本期事实】晚上刷短视频 5 次，共 6 小时。
【正负模式】负面：晚上刷短视频；正面：跑步 1 次。
【建议】1. 触发场景：下班回家后；动作：把手机放客厅充电；怎么衡量：21 点后不碰手机。
【下期观察】21 点后刷短视频 ≤ 3 次。"""


async def test_review_returns_sections_and_enriched_payload(client: AsyncClient, fake_llm):
    fake_llm.responses = [{"content": FIVE_SECTIONS}]
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    monday = datetime(2026, 11, 16, 2, 0, tzinfo=timezone.utc)

    await _seed_activity(
        user_id, monday, "刷短视频", duration_minutes=120, time_of_day="evening",
        detail="下班躺床上", tags=["下班后"],
    )
    await _seed_activity(
        user_id, monday + timedelta(days=1), "刷短视频", duration_minutes=60,
        time_of_day="evening",
    )
    await _seed_activity(
        user_id, monday + timedelta(days=2), "跑步", category="运动",
        duration_minutes=30, time_of_day="morning",
    )
    await _seed_previous_review(
        user_id, "2026-11-09", "上期观察：21 点后刷短视频 ≤ 3 次。"
    )

    resp = await client.post(
        "/api/v1/summaries/generate",
        json={"period_type": "week", "period_start": "2026-11-16"},
        headers=headers,
    )
    assert resp.status_code == 200, resp.text
    body = resp.json()
    assert [item["title"] for item in body["sections"]] == [
        "上期对照", "本期事实", "正负模式", "建议", "下期观察",
    ]
    assert body["sections"][0]["body"].startswith("上期没有复盘")

    user_message = fake_llm.calls[0][1]["content"]
    assert "时段" in user_message
    assert "最近活动" in user_message
    assert "21 点后刷短视频 ≤ 3 次" in user_message
    assert "下班躺床上" in user_message


async def test_recent_activities_take_last_30_not_first_30(client: AsyncClient, fake_llm):
    fake_llm.responses = [{"content": FIVE_SECTIONS}]
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    start = datetime(2026, 11, 16, 2, 0, tzinfo=timezone.utc)
    for index in range(35):
        await _seed_activity(
            user_id, start + timedelta(minutes=index), f"a{index:02d}", category="其他",
            behavior_key="活动",
        )

    resp = await client.post(
        "/api/v1/summaries/generate",
        json={"period_type": "week", "period_start": "2026-11-16"},
        headers=headers,
    )
    assert resp.status_code == 200
    user_message = fake_llm.calls[0][1]["content"]
    assert "a34" in user_message
    assert "a04" not in user_message


async def test_old_summary_without_sections_falls_back(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    monday = datetime(2026, 11, 16, 2, 0, tzinfo=timezone.utc)
    await _seed_activity(user_id, monday, "跑步", category="运动")
    await _seed_activity(user_id, monday + timedelta(days=1), "开会", category="工作")
    async with SessionLocal() as session:
        session.add(
            Summary(
                user_id=uuid.UUID(user_id),
                period_type="week",
                period_start=monday.date(),
                content="旧版总结，没有分节标题，但内容足够长，可以正常显示。",
                model="test",
                prompt_version="m4-v1",
                source_updated_at=monday,
            )
        )
        await session.commit()

    resp = await client.get(
        "/api/v1/summaries?period_type=week&period_start=2026-11-16", headers=headers
    )
    assert resp.status_code == 200
    assert resp.json()["sections"] == []
    assert "旧版总结" in resp.json()["content"]
```

- [x] **Step 2: 运行确认失败**

```bash
uv run pytest tests/test_summaries_review.py -v
```

Expected: `sections` 不存在 / payload 里没有「最近活动」。

- [x] **Step 3: 扩展 schema**

`app/schemas/summary.py`：

```python
from pydantic import BaseModel, Field


class SummarySection(BaseModel):
    title: str
    body: str


class SummaryOut(BaseModel):
    period_type: str
    period_start: date
    content: str
    sections: list[SummarySection] = Field(default_factory=list)
    model: str
    generated_at: datetime
    stale: bool
```

- [x] **Step 4: 改复盘服务**

`app/services/summaries.py`：

1. `SUMMARY_PROMPT_VERSION = "m4-v2"`。
2. 替换 `SYSTEM_PROMPT` 为五段版本（见 spec 9.4）。
3. 新增：

```python
import re
from zoneinfo import ZoneInfo


def _previous_period_start(period_type: str, period_start: date) -> date:
    if period_type == "day":
        return period_start - timedelta(days=1)
    if period_type == "week":
        return period_start - timedelta(days=7)
    return (period_start.replace(day=1) - timedelta(days=1)).replace(day=1)


async def _previous_review_text(
    session: AsyncSession, user: User, period_type: str, period_start: date
) -> str:
    previous_start = _previous_period_start(period_type, period_start)
    row = await session.scalar(
        select(Summary).where(
            Summary.user_id == user.id,
            Summary.period_type == period_type,
            Summary.period_start == previous_start,
        )
    )
    return row.content[:800] if row else "无"


def _time_label(activity: Activity, timezone_name: str) -> str:
    local = activity.occurred_at.astimezone(ZoneInfo(timezone_name))
    if activity.time_precision == "minute":
        return local.strftime("%m/%d %H:%M")
    if activity.time_precision == "hour":
        return f"{local.strftime('%m/%d')} {local.hour} 点左右"
    if activity.time_precision == "period":
        labels = {"morning": "上午", "afternoon": "下午", "evening": "晚上", "night": "夜里"}
        return f"{local.strftime('%m/%d')} {labels.get(activity.time_of_day, '未注明')}"
    if activity.time_precision == "day":
        return f"{local.strftime('%m/%d')} 当天"
    return "未注明"


SECTION_RE = re.compile(r"^【([^】]+)】\s*(.*)$")


def split_sections(content: str) -> list[dict]:
    sections: list[dict] = []
    current: dict | None = None
    for raw_line in content.splitlines():
        line = raw_line.strip()
        match = SECTION_RE.match(line)
        if match:
            if current:
                sections.append(current)
            current = {"title": match.group(1).strip(), "body": match.group(2).strip()}
        elif current:
            current["body"] = f"{current['body']}\n{line}".strip()
    if current:
        sections.append(current)
    return [item for item in sections if item["title"] and item["body"]]
```

4. 在 `generate_summary` 中，把 `summary_data = stats.aggregate(activities)` 之后的 `lines`/`payload` 替换为：

```python
    behaviors = stats.group_by_behavior(activities, user.timezone)
    behavior_lines = []
    for key, item in sorted(
        behaviors.items(),
        key=lambda pair: (
            -(pair[1]["did_count"] + pair[1]["did_not_count"]),
            -pair[1]["duration_minutes"],
            pair[0],
        ),
    )[:20]:
        slots = " ".join(
            f"{stats.SLOT_LABELS[slot]}{item['by_time_of_day'][slot]['did_count']}"
            for slot in ("morning", "afternoon", "evening", "night")
        )
        behavior_lines.append(
            f"- {key} / {item['category']} / did {item['did_count']} 次 "
            f"{item['duration_minutes']} 分钟 / did_not {item['did_not_count']} 次 / 时段 {slots}"
        )

    recent_lines = []
    for activity in activities[-30:]:
        detail = f" / 上下文：{activity.detail}" if activity.detail else ""
        tags = f" / 标签：{','.join(activity.tags)}" if activity.tags else ""
        outcomes = f" / 效果：{','.join(activity.outcomes)}" if activity.outcomes else ""
        recent_lines.append(
            f"- {_time_label(activity, user.timezone)} {activity.title} / "
            f"{activity.category} / {activity.behavior_kind} / "
            f"{activity.duration_minutes or '未知'} 分钟{outcomes}{detail}{tags}"
        )

    previous_review = await _previous_review_text(session, user, period_type, period_start)
    payload = (
        f"周期：{period_type}，起始：{period_start.isoformat()}\n"
        f"活动数：{len(activities)}，分类：{summary_data['categories']}\n"
        f"情绪均值：{summary_data['mood_average']}，自律：{summary_data['self_control_count']}，"
        f"未完成：{summary_data['missed_count']}\n"
        f"上一周期：{previous_summary}\n"
        f"行为聚合：\n" + "\n".join(behavior_lines) + "\n"
        f"最近活动（按时间倒序，最多 30 条）：\n" + "\n".join(recent_lines) + "\n"
        f"上期复盘（原文，最多 800 字）：\n{previous_review}\n"
    )
```

> `activities[-30:]` 是**最后 30 条**（`fetch_activities` 按时间升序）；这样忙的一周后半段也能进模型。

5. `api/summaries.py` 的 `_to_out`：

```python
from app.schemas.summary import SummarySection


def _to_out(summary: Summary, stale: bool) -> SummaryOut:
    return SummaryOut(
        period_type=summary.period_type,
        period_start=summary.period_start,
        content=summary.content,
        sections=[
            SummarySection(**item)
            for item in summary_service.split_sections(summary.content)
        ],
        model=summary.model,
        generated_at=summary.generated_at,
        stale=stale,
    )
```

- [x] **Step 5: 运行确认通过**

```bash
uv run pytest tests/test_summaries_review.py tests/test_summaries.py -v
```

Expected: 全部 PASS。若 `test_summary_prompt_includes_previous_period` 失败，确认 payload 里保留了 `"上一周期"` 字样。

- [x] **Step 6: 提交**

```bash
git add app/services/summaries.py app/schemas/summary.py app/api/summaries.py tests/test_summaries_review.py
git commit -m "feat(summaries): add five-section review with context and previous review"
```

---

## Task 7: 文档与全量验证

**Files:**
- Modify: `backend/README.md`

- [x] **Step 1: 更新 README**

在 `M3 统计` 节补充：

```markdown
### 行为统计（本次改版）

- `GET /api/v1/stats/period?type=week&anchor=2026-11-18`：周/月/年的行为聚合。
  - 行为按 `behavior_key` 聚合，带 `by_time_of_day`（上午/下午/晚上/夜里/未注明）和 8 期趋势（年 5 期）。
  - `anchor` 归一：week→周一、month→月首、year→年首。
- `GET /api/v1/stats/day` 的 `timeline` 增加 `entry_id / raw_text / input_at / outcomes / time_precision / time_of_day`；
  新增 `pending_entries`（失败或 0 活动的条目）。
```

在 `M4 账号与总结` 节补充：

```markdown
### 复盘（本次改版）

- `POST /api/v1/summaries/generate` 与 `GET /api/v1/summaries` 增加 `sections`：
  `【上期对照】【本期事实】【正负模式】【建议】【下期观察】`。
- 复盘输入包含行为聚合 + 时段分布 + 最近 30 条活动（倒序）+ 上期复盘原文；不再只取前 20 条。
- 提示词版本：解析 `m2-v4`，复盘 `m4-v2`；旧总结没有分节标题时 `sections=[]`。
```

- [x] **Step 2: 跑后端全量测试**

```bash
uv run pytest -q
```

Expected: 全部 PASS（含旧的 132 个 + 新增用例）。

- [x] **Step 3: 跑解析评估**

```bash
uv run python scripts/eval_parser.py
```

Expected: `accuracy=100% (50/50)` 或 ≥90%；退出码 0。

- [x] **Step 4: 手工复盘验证**

用真实 key 起服务，造一周数据（可走 API）：

```bash
uv run uvicorn app.main:app --reload --port 8000
```

用测试账号记录 3 条「晚上刷短视频」+ 1 条「跑步」，调用：

```bash
curl -X POST http://127.0.0.1:8000/api/v1/summaries/generate \
  -H "Authorization: Bearer <token>" -H "Content-Type: application/json" \
  -d '{"period_type":"week","period_start":"2026-11-16"}'
```

检查：五段齐全、`【本期事实】` 有晚上次数/时长、`【建议】` 有 10 分钟内动作、`【下期观察】` 可量化。

- [x] **Step 5: 提交**

```bash
git add README.md
git commit -m "docs(backend): document behavior stats and five-section review"
```

---

## 自查（Spec 覆盖）

| Spec 章节 | 任务 |
| --- | --- |
| 4.3 默认刚刚 / 9.1–9.3 | Task 1 |
| 8.1–8.2 行为聚合 / 时段 | Task 2 |
| 6.2 周期归一 / 8.3 趋势 | Task 3 |
| 7.2 `/stats/period` / 6.3–6.6 | Task 4 |
| 7.1 `/stats/day` 扩展 / 5.2 | Task 5 |
| 6.7 详情数据 / 6.8 复盘 / 7.3 / 9.4–9.6 | Task 6 |
| 13.1 后端测试 / 14 发布 | Task 7 |

客户端（今日页、统计页、复盘弹层）不在此计划内；等 Task 1–6 的 API 合并后，按同目录另写 `2026-11-18-client-today-stats-review.md`，并在客户端计划里引用本计划的接口契约。

## 执行顺序

1 → 2 → 3 → 4 → 5 → 6 → 7。Task 1 可独立先合；Task 4 依赖 Task 2/3；Task 6 依赖 Task 2；Task 5 依赖 Task 1/2 的字段。

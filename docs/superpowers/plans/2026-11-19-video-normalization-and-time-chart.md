# 视频归一化与分类时长图 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把娱乐视频合并为「刷视频」、学习视频归「学习」，并在统计页日/周/月/年展示分类时长环形图（只统计已记录时长并标注缺失）。

**Architecture:** 新增纯函数归一化模块，解析入库与统计聚合共用；`/stats/day` 与 `/stats/period` 补 `categories` / `missing_duration_count`；客户端加 `CategoryTimeChart`，四个页签总览下方展示。

**Tech Stack:** FastAPI + Pydantic v2 + pytest；Flutter + Riverpod + fl_chart。

---

### Task 1: 归一化模块与单测

**Files:**
- Create: `backend/app/services/normalization.py`
- Test: `backend/tests/test_normalization.py`

- [ ] **Step 1: 写失败测试**

```python
from app.services.normalization import canonicalize

def test_leisure_video_aliases_merge():
    for key in ["看视频", "刷视频", "看短视频", "刷短视频", "短视频"]:
        assert canonicalize(key, "休息娱乐") == ("刷视频", "休息娱乐")

def test_learning_video_alias():
    assert canonicalize("看学习视频", "休息娱乐") == ("看学习视频", "学习")
    assert canonicalize("看课程", "其他") == ("看学习视频", "学习")

def test_generic_video_with_learning_hint():
    assert canonicalize("看视频", "休息娱乐", title="看机器学习课程") == ("看学习视频", "学习")
    assert canonicalize("看视频", "学习") == ("看学习视频", "学习")

def test_phone_aliases():
    assert canonicalize("看手机", "其他") == ("玩手机", "休息娱乐")
    assert canonicalize("玩手机", "休息娱乐") == ("玩手机", "休息娱乐")

def test_other_behavior_unchanged():
    assert canonicalize("跑步", "运动") == ("跑步", "运动")
    assert canonicalize(" 看剧 ", "休息娱乐") == ("看剧", "休息娱乐")
    assert canonicalize(None, "其他") == ("", "其他")

def test_did_not_video_keeps_behavior():
    assert canonicalize("刷短视频", "休息娱乐") == ("刷视频", "休息娱乐")
```

- [ ] **Step 2: 运行确认失败**

`cd backend && .\.venv\Scripts\python.exe -m pytest tests/test_normalization.py -q`
Expected: FAIL（模块不存在）

- [ ] **Step 3: 实现**

```python
VIDEO_LEISURE = "刷视频"
VIDEO_LEARNING = "看学习视频"
PHONE = "玩手机"

_LEISURE_ALIASES = frozenset({"看视频", "刷视频", "看短视频", "刷短视频", "短视频"})
_LEARNING_ALIASES = frozenset({"看学习视频", "学习视频", "看课程", "看教程", "看讲座", "学习课程"})
_PHONE_ALIASES = frozenset({"玩手机", "看手机"})
_LEARNING_HINTS = ("学习", "课程", "教程", "讲座", "网课", "公开课", "知识")


def canonicalize(
    behavior_key: str | None,
    category: str,
    title: str | None = None,
    tags: list[str] | None = None,
    detail: str | None = None,
) -> tuple[str, str]:
    key = (behavior_key or "").strip()
    if not key:
        return key, category
    if key in _LEARNING_ALIASES:
        return VIDEO_LEARNING, "学习"
    if key in _LEISURE_ALIASES:
        text = " ".join([title or "", detail or "", *(tags or [])])
        if category == "学习" or any(hint in text for hint in _LEARNING_HINTS):
            return VIDEO_LEARNING, "学习"
        return VIDEO_LEISURE, "休息娱乐"
    if key in _PHONE_ALIASES:
        return PHONE, "休息娱乐"
    return key, category


def canonicalize_activity(item: dict) -> dict:
    key, category = canonicalize(
        item.get("behavior_key"),
        item.get("category", "其他"),
        item.get("title"),
        item.get("tags"),
        item.get("detail"),
    )
    return {**item, "behavior_key": key or None, "category": category}
```

- [ ] **Step 4: 通过并提交**

`pytest tests/test_normalization.py -q` → PASS
`git add ... && git commit -m "feat(parse): add behavior normalization"`

---

### Task 2: 提示词 m2-v5 + 评估集 + 入库归一

**Files:**
- Modify: `backend/app/services/prompt.py`
- Modify: `backend/app/services/entries.py`（`_to_activity`）
- Modify: `backend/tests/test_prompt.py`
- Modify: `backend/tests/fixtures/parse_cases.jsonl`
- Modify: `backend/tests/test_fixtures.py`（50 → 56）

- [ ] **Step 1: 更新测试**

`test_prompt.py` 版本断言改 `m2-v5`；fixtures 断言改 56。

- [ ] **Step 2: 提示词加规则**

在 `prompt.py` 规则 13 后追加：

```
14. 视频类：娱乐性视频（看视频/刷视频/看短视频/刷短视频）统一 behavior_key="刷视频"、category="休息娱乐"；学习课程/教程/讲座/学习内容统一 behavior_key="看学习视频"、category="学习"；没有学习线索的"看视频"按娱乐处理。
15. 玩手机/看手机统一 behavior_key="玩手机"、category="休息娱乐"，不要并入视频。
```

`PROMPT_VERSION = "m2-v5"`。

- [ ] **Step 3: 入库归一**

`entries.py::_to_activity` 开头：

```python
item = normalization.canonicalize_activity(item)
```

（import `from app.services import normalization`。）

- [ ] **Step 4: 评估集追加 6 条**（JSONL）

```jsonl
{"text":"刷了半小时短视频","expect_kind":"did","expect_keyword":"刷视频"}
{"text":"看了会儿视频","expect_kind":"did","expect_keyword":"刷视频"}
{"text":"看了半小时机器学习课程","expect_kind":"did","expect_keyword":"看学习视频"}
{"text":"看了一节教学视频","expect_kind":"did","expect_keyword":"看学习视频"}
{"text":"玩了一小时手机","expect_kind":"did","expect_keyword":"玩手机"}
{"text":"今天没刷视频","expect_kind":"did_not","expect_keyword":"刷视频"}
```

- [ ] **Step 5: 测试 + 提交**

`pytest tests/test_prompt.py tests/test_fixtures.py tests/test_entries.py -q`
`git commit -m "feat(parse): normalize video behaviors in prompt and storage"`

---

### Task 3: 统计层归一 + 分类时长/缺失计数

**Files:**
- Modify: `backend/app/services/stats.py`
- Modify: `backend/tests/test_stats_aggregate.py`
- Modify: `backend/tests/test_stats_period.py`（期望键改「刷视频」）

- [ ] **Step 1: 失败测试**

在 `test_stats_aggregate.py` 追加：

```python
def test_video_aliases_merge_in_grouping():
    items = [
        _Activity("a", _at(2), "看短视频", "休息娱乐", behavior_key="看短视频", duration_minutes=10),
        _Activity("b", _at(3), "刷短视频", "休息娱乐", behavior_key="刷短视频", duration_minutes=20),
    ]
    groups = stats.group_by_behavior(items, "Asia/Shanghai")
    assert set(groups) == {"刷视频"}
    assert groups["刷视频"]["did_count"] == 2
    assert groups["刷视频"]["duration_minutes"] == 30


def test_category_totals_and_missing_duration():
    items = [
        _Activity("a", _at(2), "看短视频", "休息娱乐", behavior_key="看短视频", duration_minutes=10),
        _Activity("b", _at(3), "刷短视频", "休息娱乐", behavior_key="刷短视频", duration_minutes=20),
        _Activity("c", _at(4), "玩手机", "休息娱乐", behavior_key="玩手机"),
        _Activity("d", _at(5), "学习视频", "学习", behavior_key="看视频", duration_minutes=30),
    ]
    cats = {item["category"]: item for item in stats.category_totals(items)}
    assert cats["休息娱乐"]["duration_minutes"] == 30
    assert cats["休息娱乐"]["count"] == 3
    assert cats["学习"]["duration_minutes"] == 30
    assert stats.missing_duration_count(items) == 1
```

- [ ] **Step 2: 实现**

`stats.py`：

```python
from app.services import normalization


def canonical_fields(activity) -> tuple[str, str]:
    return normalization.canonicalize(
        getattr(activity, "behavior_key", None),
        getattr(activity, "category", "其他"),
        getattr(activity, "title", None),
        getattr(activity, "tags", None),
        getattr(activity, "detail", None),
    )


def category_totals(activities: list[Activity]) -> list[dict]:
    counts: Counter[str] = Counter()
    durations: dict[str, int] = defaultdict(int)
    for item in activities:
        if item.behavior_kind != "did":
            continue
        _, category = canonical_fields(item)
        counts[category] += 1
        durations[category] += item.duration_minutes or 0
    return [
        {"category": category, "count": counts[category], "duration_minutes": durations[category]}
        for category in sorted(counts, key=lambda c: (-durations[c], -counts[c], c))
    ]


def missing_duration_count(activities: list[Activity]) -> int:
    return sum(
        1
        for item in activities
        if item.behavior_kind == "did" and item.duration_minutes is None
    )
```

`behavior_group_key` 改用 `canonical_fields` 的 key；`group_by_behavior` 的 `category` 计数用规范分类；`aggregate` 的 `categories` 用 `category_totals`，`behavior_comparison` 用规范 key；`day_summary`/`period_summary` 增加 `"missing_duration_count"`。

- [ ] **Step 3: 更新旧测试期望**

`test_stats_period.py` 中「刷短视频」相关期望改为「刷视频」；`test_stats_api_period` 若断言键也同步。

- [ ] **Step 4: 测试 + 提交**

`pytest tests/test_stats_aggregate.py tests/test_stats_period.py tests/test_stats_api_period.py -q`
`git commit -m "feat(stats): normalize video behaviors and add category totals"`

---

### Task 4: 接口字段

**Files:**
- Modify: `backend/app/schemas/stats.py`
- Modify: `backend/app/api/stats.py`
- Test: `backend/tests/test_stats_period.py`、`backend/tests/test_stats_api_day.py`

- [ ] **Step 1: schema**

```python
class PeriodSummary(BaseModel):
    ...
    missing_duration_count: int = 0


class PeriodStats(BaseModel):
    ...
    categories: list[CategoryStat]
    missing_duration_count: int
```

`DayStats` 增加 `missing_duration_count: int`。

- [ ] **Step 2: api**

`_period_payload` 增加：

```python
"categories": stats.category_totals(activities),
"missing_duration_count": stats.missing_duration_count(activities),
```

`period_stats` 返回 `PeriodStats(..., categories=..., missing_duration_count=...)`。
`day_stats` 的 `summary` 已由 `day_summary` 带 `categories` 和 `missing_duration_count`；DayStats 字段接住。

- [ ] **Step 3: 测试**

period 响应断言：

```python
assert body["missing_duration_count"] == 0
cats = {item["category"]: item for item in body["categories"]}
assert cats["休息娱乐"]["duration_minutes"] == 180
assert cats["运动"]["duration_minutes"] == 30
```

day 响应断言 `missing_duration_count`。

- [ ] **Step 4: 提交**

`git commit -m "feat(stats): expose category time and missing durations"`

---

### Task 5: 客户端模型 + 环形图 + 页面接入

**Files:**
- Modify: `client/lib/data/day_period_models.dart`
- Create: `client/lib/features/stats/category_time_chart.dart`
- Modify: `client/lib/features/stats/stats_page.dart`
- Modify: `client/lib/features/day/day_view.dart`（可选 header）
- Test: `client/test/day_period_models_test.dart`、`client/test/category_time_chart_test.dart`、`client/test/stats_page_test.dart`

- [ ] **Step 1: 模型**

`PeriodStats` 增加 `categories`、`missingDurationCount`；`DayView` 增加 `categories`、`missingDurationCount`。

- [ ] **Step 2: 组件**

`CategoryTimeChart`：`PieChart` 环形图、中心总分钟、图例、底部 `已记录 N 分钟 · 另有 M 条未记录时长`；总时长 0 显示「还没有可统计的时长」。

- [ ] **Step 3: 接入**

- period：`StatsSummaryStrip` 之后插 `CategoryTimeChart`
- day：`DayViewBody` 加 `Widget? header`，放在 `DaySummaryStrip` 后；统计页日页签传入 chart，今日页不传

- [ ] **Step 4: 测试**

模型解析、chart widget、stats page；`flutter test` 全绿。

- [ ] **Step 5: 提交**

`git commit -m "feat(client): add category time donut chart"`

---

### Task 6: 全量验证与发布

- [ ] **Step 1: 后端**

`cd backend && .\.venv\Scripts\python.exe -m pytest -q`（期望全绿）
`alembic check`

- [ ] **Step 2: 客户端**

`cd client && flutter analyze && flutter test`

- [ ] **Step 3: 真实数据验收**

用线上数据确认：`刷视频 7 次 / 147 分钟`；今日环形图休息娱乐 147 + 学习 60；缺失 2 条。

- [ ] **Step 4: 发布**

后端：`rsync` 代码到 `/opt/record_myself`、`systemctl restart record`
前端：`flutter build web --base-href=/record/ --dart-define=API_BASE_URL=http://<SERVER_IP>/record`，上传 `record/`

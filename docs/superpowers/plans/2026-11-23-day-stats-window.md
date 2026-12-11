# 每日统计窗口 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让用户设置全局每日统计窗口（如 06:00–22:00），日统计饼图以窗口总时长为 100%，未记录时间显示为灰色扇区。

**Architecture:** 后端在 `users` 表存两个可空 TIME 字段，`/stats/day` 新增 `window` 聚合对象；客户端设置页读写 `/me`，`CategoryTimeChart` 在窗口启用时渲染“分类 + 未记录”。窗口只影响日统计展示，不影响时间线、周/月/复盘。

**Tech Stack:** FastAPI + SQLAlchemy + Alembic + Pydantic v2；Flutter + Riverpod + fl_chart。

---

### Task 1: 用户统计窗口字段与 /me 校验

**Files:**
- Modify: `backend/app/models/user.py`
- Create: `backend/alembic/versions/c8d2e3f4a5b6_day_stats_window.py`
- Modify: `backend/app/schemas/auth.py`
- Modify: `backend/app/api/me.py`
- Test: `backend/tests/test_me_window.py`

- [ ] 写失败测试：注册用户，PATCH `/me` 传 `day_window_start=06:00`、`day_window_end=22:00`，断言 200 且返回 `06:00`/`22:00`；只传一个或 `start>=end` 返回 422；传两个 null 清空。
- [ ] 加 `day_window_start` / `day_window_end`（`Time`，nullable）到 User。
- [ ] 迁移：add columns。
- [ ] `UserOut` 增加字段并用 `field_serializer` 输出 `HH:MM`；`MeUpdateRequest` 增加可选 `time` 字段，`model_validator` 校验成对且 `start < end`。
- [ ] `update_me` 在 `model_fields_set` 包含窗口字段时同时赋值。
- [ ] 跑 `pytest tests/test_me_window.py`。
- [ ] Commit。

### Task 2: 日统计 window 聚合

**Files:**
- Modify: `backend/app/schemas/stats.py`
- Modify: `backend/app/services/stats.py`
- Modify: `backend/app/api/stats.py`
- Test: `backend/tests/test_stats_window.py`

- [ ] 写失败测试：用户设置 06:00–22:00，播种 08:00/21:30/23:00/无时长/`time_precision=day` 的活动，断言 total=960、裁剪分钟、outside/unknown 计数、`recorded/unrecorded`。
- [ ] 新增 `WindowStats` schema（enabled/start/end/total_minutes/recorded_minutes/unrecorded_minutes/overlapping/unknown_time_count/outside_count/categories）。
- [ ] `stats.day_window_stats(activities, user, day)`：只处理有时间的 did + 有 duration；按 `occurred_at + duration` 与窗口求交集；分类用 `canonical_fields`；返回 None 表示未启用。
- [ ] `DayStats.window` 可选；`/stats/day` 写入。
- [ ] 跑测试。
- [ ] Commit。

### Task 3: 客户端设置

**Files:**
- Modify: `client/lib/data/models.dart`
- Create: `client/lib/data/settings_repository.dart`
- Modify: `client/lib/state/providers.dart`
- Modify: `client/lib/features/settings/settings_page.dart`
- Test: `client/test/settings_page_test.dart`

- [ ] `User` 增加 `dayWindowStart/End` 可选字段并从 JSON 读取。
- [ ] `SettingsRepository`：`me()`、`updateDayWindow(String? start, String? end)`，调用 `/api/v1/me`。
- [ ] 设置页加载当前用户；开关 + `showTimePicker`；保存调用仓库；错误 SnackBar；成功后 `ref.invalidate(dayViewProvider)`。
- [ ] 测试：关闭时保存 null；开启并选择时间后保存字符串；API 失败显示错误。
- [ ] Commit。

### Task 4: 日统计饼图渲染窗口

**Files:**
- Modify: `client/lib/data/day_period_models.dart`
- Modify: `client/lib/features/stats/category_time_chart.dart`
- Modify: `client/lib/features/stats/stats_page.dart`
- Modify: `client/lib/features/day/day_view.dart`（DayViewBody 传 window）
- Test: `client/test/category_time_chart_test.dart`

- [ ] 新增 `WindowStats` 模型及 `DayView.window`。
- [ ] `CategoryTimeChart` 增加 `window` 参数：启用时总量=window.totalMinutes，加“未记录”灰色扇区；分类图例显示占窗口/占已记录；底部提示 unknown/outside/missing。
- [ ] 日统计页把 `view.window` 传入图表。
- [ ] 测试：960 总量、未记录 448、图例百分比、overlapping 提示。
- [ ] Commit。

### Task 5: 部署与验证

- [ ] 后端迁移 + 重启。
- [ ] Web/APK 构建上传。
- [ ] 生产 API 用临时用户验证窗口设置和 `/stats/day.window`。
- [ ] 验证真实数据：06:00–22:00 应得到 960/342/448。

# 视频行为归一化与分类时长图 · 设计文档

- 日期：2026-11-19
- 状态：待实现
- 关联：`2026-11-18-stats-and-today-redesign.md`（本期在其行为榜/总览基础上扩展）

## 0. 摘要

两件事：

1. **视频类行为归一化**：娱乐视频（看视频/刷视频/看短视频/刷短视频）统一为 `刷视频`；学习类视频统一为 `看学习视频` 并归「学习」；`玩手机/看手机` 统一为 `玩手机`，保持独立。
2. **时间去向可视化**：统计页日/周/月/年四个页签，在总览下方增加分类时长环形图；只统计有明确时长的 `did` 记录，并标注未记录时长的条数。

历史数据不迁移：新数据入库前归一，旧数据在统计聚合时归一。

## 1. 背景与现状

当前解析提示词 `m2-v4`，分类固定 8 类；`behavior_key` 只做去空白/大小写合并，不做同义合并（见 2026-11-18 设计 §8.1，同义拆分被列为已知风险）。

线上真实数据（用户 2026-11-19）：

| behavior_key | category | 次数 | 时长 |
|---|---|---:|---:|
| 看短视频 | 休息娱乐 | 5 | 67 |
| 刷短视频 | 休息娱乐 | 2 | 80 |
| 玩手机 | 休息娱乐 | 1 | 0 |
| 看手机 | 休息娱乐 | 1 | 0 |
| 听书 | 学习 | 1 | 60 |
| 学习机器学习数学基础 | 学习 | 1 | 0 |

同一天的视频被拆成两个行为，行为榜和主卡无法体现「今天视频一共 147 分钟」；同时「看视频」是娱乐还是学习没有口径。

## 2. 目标与非目标

### 2.1 目标

- 娱乐视频合并为一个行为键；学习视频单列并归「学习」；手机娱乐单列
- 统计页四个页签都能看到「时间花在哪些分类」的环形图
- 缺失时长透明标注，不估算、不编造
- 历史数据统计时自动合并，不改数据库结构
- 解析、统计、复盘、导出使用同一套归一规则

### 2.2 非目标

- 不重解析历史条目
- 不新增分类、不改 8 类分类体系
- 不做时长估算、不引入新字段（如 duration_source）
- 不改复盘提示词
- 不做环形图交互（点击钻取等）

## 3. 归一化规则

### 3.1 规范键

| 常量 | 值 | 分类 |
|---|---|---|
| `VIDEO_LEISURE` | `刷视频` | 休息娱乐 |
| `VIDEO_LEARNING` | `看学习视频` | 学习 |
| `PHONE` | `玩手机` | 休息娱乐 |

### 3.2 别名集合

- 娱乐视频：`看视频`、`刷视频`、`看短视频`、`刷短视频`、`短视频`
- 学习视频：`看学习视频`、`学习视频`、`看课程`、`看教程`、`看讲座`、`学习课程`
- 手机：`玩手机`、`看手机`

### 3.3 判定算法

输入：`behavior_key`（可空）、`category`、`title`、`tags`、`detail`。

1. `key = behavior_key.strip()`；为空则不做归一（统计层仍回退 title）。
2. `key` 在学习视频集合 → 返回 `(看学习视频, 学习)`。
3. `key` 在娱乐视频集合：
   - 若 `category == "学习"`，或 `title/tags/detail` 命中学习线索词（`学习`、`课程`、`教程`、`讲座`、`网课`、`公开课`、`知识`）→ 返回 `(看学习视频, 学习)`；
   - 否则返回 `(刷视频, 休息娱乐)`。
4. `key` 在手机集合 → 返回 `(玩手机, 休息娱乐)`。
5. 其他情况 → 原样返回 `(key, category)`。

说明：

- 只对上述别名做分类覆盖；其他行为不改分类。
- 泛泛的「看视频」默认按娱乐处理。
- 关键词只用于消歧，不把「看视频」以外的行为改成学习。
- 中文键不做大小写处理；如出现拉丁字符，统一 `casefold()` 仅用于比较，返回原规范键。

### 3.4 落地位置

新增 `backend/app/services/normalization.py`：

- `canonicalize(behavior_key, category, title=None, tags=None, detail=None) -> tuple[str, str]`
- `canonicalize_activity(item: dict) -> dict`（返回副本，供入库前使用）
- 纯函数，无数据库/网络依赖

应用点：

1. **解析入库**：`app/services/entries.py::_to_activity` 调用 `canonicalize_activity`，写入规范 `behavior_key/category`。create/update/reparse 共用。
2. **统计聚合**：`app/services/stats.py` 中：
   - `behavior_group_key(activity)` 使用规范键
   - 分类相关聚合（`aggregate`、`group_by_behavior`、`daily_buckets`、`period_summary`）使用规范分类
   - `behavior_comparison`、`top_tags`、克制区同步使用规范键
3. **复盘/总结**：已通过 `stats.group_by_behavior` 读取，自动一致，无需改提示词。

## 4. 提示词 `m2-v5`

`backend/app/services/prompt.py`：

- `PROMPT_VERSION = "m2-v5"`
- 追加规则：
  - 娱乐性视频（刷视频、看视频、看短视频、刷短视频、短视频）统一 `behavior_key="刷视频"`、`category="休息娱乐"`，tags 可含「短视频」。
  - 学习类视频（课程、教程、讲座、学习内容）统一 `behavior_key="看学习视频"`、`category="学习"`。
  - 玩手机/看手机 → `behavior_key="玩手机"`、`category="休息娱乐"`，不要并入视频。
  - 没有学习线索的「看视频」按娱乐处理。
- `backend/tests/test_prompt.py` 更新版本断言。

评估集 `backend/tests/fixtures/parse_cases.jsonl` 追加：

| 输入 | 期望 |
|---|---|
| 刷了半小时短视频 | did / 刷视频 / 30 / 休息娱乐 |
| 看了会儿视频 | did / 刷视频 / null / 休息娱乐 |
| 看了半小时机器学习课程 | did / 看学习视频 / 30 / 学习 |
| 看了一节教学视频 | did / 看学习视频 / 学习 |
| 玩了一小时手机 | did / 玩手机 / 60 / 休息娱乐 |
| 今天没刷视频 | did_not / 刷视频 / 休息娱乐 |

评估脚本 `scripts/eval_parser.py` 支持多关键词（已有 `a|b` 语法）；重跑目标 ≥90%。

## 5. 统计接口

### 5.1 响应字段

`backend/app/schemas/stats.py`：

- `PeriodStats` 增加：
  - `categories: list[CategoryStat]`
  - `missing_duration_count: int`
- `DayStats` 增加：
  - `missing_duration_count: int`
- `CategoryStat` 复用现有 `(category, count, duration_minutes)`。

### 5.2 计算口径

- `categories`：本期 `did` 活动，按**规范分类**聚合：
  - `count`：该分类的 `did` 条数（包含未写时长的）
  - `duration_minutes`：该分类 `did` 时长合计
  - 排序：时长降序 → 次数降序 → 分类名
- `missing_duration_count`：本期 `did` 中 `duration_minutes is null` 的条数
- `did_not` 不参与分类时长和缺失计数
- 软删除的 entry/activity 不计入（沿用现有查询）

实现：在 `stats.py` 增加 `category_totals(activities)` 和 `missing_duration_count(activities)`，供 `/stats/day` 与 `/stats/period` 共用。

### 5.3 接口

- `GET /stats/period`：返回上述新字段
- `GET /stats/day`：返回 `missing_duration_count`；`categories` 已存在
- 旧 `/stats/week`、`/stats/month`：不新增字段（客户端新统计页不再使用）

## 6. 客户端

### 6.1 模型

- `PeriodStats` 增加 `categories`、`missingDurationCount`
- `DayView` 增加 `categories`、`missingDurationCount`
- 现有 `CategoryStat` 复用

### 6.2 组件 `CategoryTimeChart`

新增 `client/lib/features/stats/category_time_chart.dart`：

- `PieChart` 环形图（`sectionsSpace` 小、中心空心）
- 颜色：复用 `features/day/timeline.dart` 的 `categoryColor(category)`
- 中心：已记录总分钟数
- 图例：色点 + 分类 + `X 分钟 · Y%`
- 底部：`已记录 N 分钟 · 另有 M 条未记录时长`（M=0 时省略后半句）
- 无时长：显示「还没有可统计的时长」，不渲染空图

### 6.3 位置

- 周/月/年：`StatsPage._buildPeriod` 中 `StatsSummaryStrip` 之后、`HeroBehaviorCard` 之前
- 日页签：`DayViewBody` 增加可选 `header` 组件，放在 `DaySummaryStrip` 之后、时间线之前；只有统计页日页签传入，今日页不传
- 空状态：无 `did` 或总时长为 0 时不显示图，保留现有空状态

### 6.4 展示口径

- 只展示时长 > 0 的分类
- 缺失时长条目不进入环形图
- 百分比按已记录总时长计算，四舍五入到整数
- `did_not` 不展示

## 7. 边界与风险

| 情况 | 处理 |
|---|---|
| 历史 `看视频` + 分类=学习 | 归一为 `看学习视频` / 学习 |
| 历史 `看视频` + 分类=休息娱乐 | 归一为 `刷视频` / 休息娱乐 |
| `没刷视频`（did_not） | 规范键 `刷视频`，did_not，归克制区 |
| 学习视频被误判 | 只对视频别名消歧；关键词命中才改学习，默认娱乐 |
| 分类被覆盖 | 仅视频别名；其他行为分类不变 |
| 总时长 0 | 不画图，提示「还没有可统计的时长」 |
| 大量缺失时长 | 图下标注条数，避免把“已记录”误读成“全部时间” |
| 合并后行为榜/主卡变化 | 预期行为；主卡按合并后的 did 次数计算 |
| 导出数据 | 保持原始 `behavior_key`（新数据已是规范键，旧数据不改） |

## 8. 测试与验收

### 8.1 后端

- `tests/test_normalization.py`：视频/学习视频/手机/大小写空格/did_not/非视频不变
- `tests/test_stats_aggregate.py`：合并后的行为组、分类时长、缺失计数、排序
- `tests/test_stats_api_period.py`：`/stats/period` 返回 `categories` 与 `missing_duration_count`
- `tests/test_stats_api_day.py`：日接口缺失计数
- `tests/test_prompt.py`：版本 `m2-v5`
- `tests/test_fixtures.py`：新增用例 JSON 合法
- 真实 LLM 评估：6 条视频用例全部通过，整体 ≥90%

### 8.2 客户端

- 模型解析测试（新字段）
- `CategoryTimeChart` widget 测试：图例、百分比、缺失提示、空状态
- 统计页/日页签渲染测试：图出现在总览下方，今日页不出现
- `flutter analyze` + 全量 `flutter test`

### 8.3 验收标准（用真实数据）

- 行为榜：`看短视频 5 次 67 分钟` + `刷短视频 2 次 80 分钟` → `刷视频 7 次 / 147 分钟`
- 今日环形图：休息娱乐 147 分钟、学习 60 分钟
- 底部：`已记录 207 分钟 · 另有 2 条未记录时长`
- 历史记录不迁移，统计时自动合并

## 9. 实施顺序

1. 归一化模块 + 单测
2. 提示词 `m2-v5` + 评估集 + 评估
3. 统计接口字段 + 测试
4. 客户端模型 + 环形图 + 页面接入 + 测试
5. 全量回归；真实数据验收

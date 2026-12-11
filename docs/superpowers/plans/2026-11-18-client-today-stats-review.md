# 客户端：今日页、统计页与复盘 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** 把 Flutter 客户端的今日页改成行为时间线，统计页改成行为优先（日/周/月/年 + 详情 + 时段分布），并把 AI 总结改成五段式复盘弹层；全部对接已完成的后端 API。

**Architecture:** 数据层新增 `DayView` / `PeriodStats` / `Summary.sections` 模型；仓库改用 `/stats/day`（扩展）、`/stats/period`、`/summaries`；状态层用 `dayViewProvider` family + `periodQueryProvider`；UI 复用 `DayViewBody` 给今日页和统计页日视图，统计页周/月/年用 `PeriodStats`，详情与复盘用 bottom sheet。后端已就绪（`feat/stats-review`，198 tests）。

**Tech Stack:** Flutter 3.11 / Dart、Riverpod 2、go_router、Dio、fl_chart、intl。

**Backend contracts:** `docs/superpowers/specs/2026-11-18-stats-and-today-redesign.md` §7；`GET /api/v1/stats/day`、`GET /api/v1/stats/period`、`GET/POST /api/v1/summaries`。

---

## 0. 前置

```bash
cd client
flutter pub get
flutter analyze
flutter test
```

- 当前测试基线约 45 个；旧 `StatsPage`/`TodayPage` 测试会随 UI 重写而更新，不要求保持旧文案。
- 所有 dart 文件路径相对 `client/`。
- 每个 Task 结束 `flutter analyze` + 定向 `flutter test`，并提交。

---

## 文件结构

| 文件 | 变更 |
| --- | --- |
| `lib/data/stats_models.dart` | 重写：`DayView`、`TimelineActivity`、`PendingEntry`、`PeriodStats`、`PeriodSummary`、`BehaviorStat`、`TimeOfDayCount`、`TrendPoint` |
| `lib/data/summary_models.dart` | `Summary.sections` → `sections`（`SummarySection`） |
| `lib/data/stats_repository.dart` | `day()` → `DayView`；`period(type, anchor)` → `PeriodStats`；移除 week/month |
| `lib/data/entries_repository.dart` | 增加 `reparse(entryId)` |
| `lib/data/summary_repository.dart` | `generate(periodType, periodStart, {force})` |
| `lib/features/day/day_time.dart` | 时间标签/分组/时长格式 |
| `lib/features/day/day_view.dart` | 共享日视图：小结 + 时间线 + 待解析 |
| `lib/features/day/timeline.dart` | 时间线行/分组/空态 |
| `lib/features/today/today_page.dart` | 用 `DayViewBody` + Composer；发送/回填/滚动 |
| `lib/features/today/composer.dart` | 发送后回填提示 |
| `lib/features/stats/stats_page.dart` | 重写：tabs/navigator/summary/hero/list/克制 |
| `lib/features/stats/behavior_detail_sheet.dart` | 趋势 + 时段分布 |
| `lib/features/stats/review_sheet.dart` | 五段复盘 |
| `lib/state/providers.dart` | `dayViewProvider` family、`periodQueryProvider`、`periodStatsProvider` |
| `lib/app.dart` | `/stats?tab=day&date=...` |
| `test/…` | 模型/仓库/控制器/组件测试 |

---

## Task 1: 数据模型

**Files:**
- Rewrite: `client/lib/data/stats_models.dart`
- Modify: `client/lib/data/summary_models.dart`
- Create: `client/test/day_view_model_test.dart`
- Create: `client/test/period_stats_model_test.dart`
- Create: `client/test/summary_sections_test.dart`

- [x] **Step 1: 写失败测试**

`test/day_view_model_test.dart`：

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/stats_models.dart';

void main() {
  test('parses day view timeline and pending', () {
    final view = DayView.fromJson({
      'date': '2026-11-18',
      'did_count': 2,
      'did_not_count': 1,
      'total_duration_minutes': 150,
      'self_control_count': 1,
      'missed_count': 0,
      'self_control_rate': 1.0,
      'mood_average': 0.0,
      'timeline': [
        {
          'id': 'a1',
          'entry_id': 'e1',
          'occurred_at': '2026-11-18T02:24:00Z',
          'time_precision': 'minute',
          'time_of_day': 'exact',
          'title': '壶铃',
          'category': '运动',
          'behavior_kind': 'did',
          'duration_minutes': 10,
          'outcomes': ['感觉不错'],
          'valence': null,
          'mood_score': 1,
          'raw_text': '做了十分钟的壶铃锻炼',
          'input_at': '2026-11-18T02:24:30Z',
        }
      ],
      'pending_entries': [
        {
          'id': 'e2',
          'raw_text': '明天打算跑步',
          'input_at': '2026-11-18T13:10:00Z',
          'status': 'parsed',
        }
      ],
    });
    expect(view.date, DateTime(2026, 11, 18));
    expect(view.timeline.single.title, '壶铃');
    expect(view.timeline.single.timePrecision, 'minute');
    expect(view.timeline.single.outcomes, ['感觉不错']);
    expect(view.pendingEntries.single.status, 'parsed');
  });
}
```

`test/period_stats_model_test.dart`：

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/stats_models.dart';

void main() {
  test('parses period stats with behavior details', () {
    final stats = PeriodStats.fromJson({
      'type': 'week',
      'anchor': '2026-11-18',
      'start': '2026-11-16',
      'end': '2026-11-22',
      'previous_start': '2026-11-09',
      'previous_end': '2026-11-15',
      'summary': {
        'did_count': 10, 'did_not_count': 2, 'total_duration_minutes': 740,
        'self_control_count': 2, 'missed_count': 1,
        'self_control_rate': 0.6667, 'mood_average': 0.3,
      },
      'previous': {
        'did_count': 8, 'did_not_count': 1, 'total_duration_minutes': 600,
        'self_control_count': 1, 'missed_count': 0,
        'self_control_rate': 1.0, 'mood_average': 0.1,
      },
      'behaviors': [
        {
          'behavior_key': '刷短视频', 'category': '休息娱乐',
          'did_count': 4, 'did_not_count': 0, 'duration_minutes': 360,
          'previous_did_count': 3, 'previous_did_not_count': 0,
          'previous_duration_minutes': 240,
          'last_occurred_at': '2026-11-18T13:30:00Z',
          'by_time_of_day': {
            'morning': {'did_count': 0, 'did_not_count': 0, 'duration_minutes': 0},
            'afternoon': {'did_count': 0, 'did_not_count': 0, 'duration_minutes': 0},
            'evening': {'did_count': 3, 'did_not_count': 0, 'duration_minutes': 300},
            'night': {'did_count': 1, 'did_not_count': 0, 'duration_minutes': 60},
            'unknown': {'did_count': 0, 'did_not_count': 0, 'duration_minutes': 0},
          },
          'trend': [
            {'period_start': '2026-11-16', 'did_count': 4, 'did_not_count': 0, 'duration_minutes': 360}
          ],
        }
      ],
    });
    expect(stats.type, 'week');
    expect(stats.start, DateTime(2026, 11, 16));
    expect(stats.summary.didCount, 10);
    expect(stats.behaviors.single.durationMinutes, 360);
    expect(stats.behaviors.single.byTimeOfDay.evening.didCount, 3);
    expect(stats.behaviors.single.trend.single.didCount, 4);
  });
}
```

`test/summary_sections_test.dart`：

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/summary_models.dart';

void main() {
  test('parses summary sections', () {
    final summary = Summary.fromJson({
      'period_type': 'week',
      'period_start': '2026-11-16',
      'content': '【上期对照】无\n【本期事实】晚上刷短视频 4 次。',
      'sections': [
        {'title': '上期对照', 'body': '无'},
        {'title': '本期事实', 'body': '晚上刷短视频 4 次。'},
      ],
      'model': 'deepseek-chat',
      'generated_at': '2026-11-18T02:30:00Z',
      'stale': false,
    });
    expect(summary.sections, hasLength(2));
    expect(summary.sections.first.title, '上期对照');
  });
}
```

- [x] **Step 2: 运行确认失败**

```bash
cd client && flutter test test/day_view_model_test.dart test/period_stats_model_test.dart test/summary_sections_test.dart
```

Expected: compile errors / missing classes.

- [x] **Step 3: 实现模型**

`lib/data/stats_models.dart` 完整替换为：

```dart
class TimelineActivity {
  const TimelineActivity({
    required this.id, required this.entryId, required this.occurredAt,
    required this.timePrecision, required this.timeOfDay, required this.title,
    required this.behaviorKind, required this.category, required this.outcomes,
    required this.rawText, required this.inputAt,
    this.durationMinutes, this.valence, this.moodScore,
  });

  final String id;
  final String entryId;
  final DateTime occurredAt;
  final String timePrecision;
  final String timeOfDay;
  final String title;
  final String behaviorKind;
  final String category;
  final List<String> outcomes;
  final String rawText;
  final DateTime inputAt;
  final int? durationMinutes;
  final String? valence;
  final int? moodScore;

  factory TimelineActivity.fromJson(Map<String, dynamic> json) => TimelineActivity(
        id: json['id'] as String,
        entryId: json['entry_id'] as String,
        occurredAt: DateTime.parse(json['occurred_at'] as String),
        timePrecision: json['time_precision'] as String,
        timeOfDay: json['time_of_day'] as String,
        title: json['title'] as String,
        behaviorKind: json['behavior_kind'] as String,
        category: json['category'] as String,
        outcomes: (json['outcomes'] as List<dynamic>? ?? const []).cast<String>(),
        rawText: json['raw_text'] as String,
        inputAt: DateTime.parse(json['input_at'] as String),
        durationMinutes: (json['duration_minutes'] as num?)?.toInt(),
        valence: json['valence'] as String?,
        moodScore: (json['mood_score'] as num?)?.toInt(),
      );
}

class PendingEntry {
  const PendingEntry({required this.id, required this.rawText, required this.inputAt, required this.status});
  final String id;
  final String rawText;
  final DateTime inputAt;
  final String status;

  factory PendingEntry.fromJson(Map<String, dynamic> json) => PendingEntry(
        id: json['id'] as String,
        rawText: json['raw_text'] as String,
        inputAt: DateTime.parse(json['input_at'] as String),
        status: json['status'] as String,
      );
}

class DayView {
  const DayView({
    required this.date, required this.didCount, required this.didNotCount,
    required this.totalDurationMinutes, required this.selfControlCount,
    required this.missedCount, required this.timeline, required this.pendingEntries,
    this.selfControlRate, this.moodAverage,
  });

  final DateTime date;
  final int didCount;
  final int didNotCount;
  final int totalDurationMinutes;
  final int selfControlCount;
  final int missedCount;
  final double? selfControlRate;
  final double? moodAverage;
  final List<TimelineActivity> timeline;
  final List<PendingEntry> pendingEntries;

  factory DayView.fromJson(Map<String, dynamic> json) => DayView(
        date: DateTime.parse(json['date'] as String),
        didCount: (json['did_count'] as num).toInt(),
        didNotCount: (json['did_not_count'] as num).toInt(),
        totalDurationMinutes: (json['total_duration_minutes'] as num).toInt(),
        selfControlCount: (json['self_control_count'] as num).toInt(),
        missedCount: (json['missed_count'] as num).toInt(),
        selfControlRate: (json['self_control_rate'] as num?)?.toDouble(),
        moodAverage: (json['mood_average'] as num?)?.toDouble(),
        timeline: (json['timeline'] as List<dynamic>)
            .map((item) => TimelineActivity.fromJson(item as Map<String, dynamic>))
            .toList(),
        pendingEntries: (json['pending_entries'] as List<dynamic>? ?? const [])
            .map((item) => PendingEntry.fromJson(item as Map<String, dynamic>))
            .toList(),
      );
}

class TimeOfDayCount {
  const TimeOfDayCount({required this.didCount, required this.didNotCount, required this.durationMinutes});
  final int didCount;
  final int didNotCount;
  final int durationMinutes;

  factory TimeOfDayCount.fromJson(Map<String, dynamic> json) => TimeOfDayCount(
        didCount: (json['did_count'] as num).toInt(),
        didNotCount: (json['did_not_count'] as num).toInt(),
        durationMinutes: (json['duration_minutes'] as num).toInt(),
      );
}

class TimeOfDayBreakdown {
  const TimeOfDayBreakdown({
    required this.morning, required this.afternoon, required this.evening,
    required this.night, required this.unknown,
  });
  final TimeOfDayCount morning;
  final TimeOfDayCount afternoon;
  final TimeOfDayCount evening;
  final TimeOfDayCount night;
  final TimeOfDayCount unknown;

  factory TimeOfDayBreakdown.fromJson(Map<String, dynamic> json) => TimeOfDayBreakdown(
        morning: TimeOfDayCount.fromJson(json['morning'] as Map<String, dynamic>),
        afternoon: TimeOfDayCount.fromJson(json['afternoon'] as Map<String, dynamic>),
        evening: TimeOfDayCount.fromJson(json['evening'] as Map<String, dynamic>),
        night: TimeOfDayCount.fromJson(json['night'] as Map<String, dynamic>),
        unknown: TimeOfDayCount.fromJson(json['unknown'] as Map<String, dynamic>),
      );
}

class TrendPoint {
  const TrendPoint({required this.periodStart, required this.didCount, required this.didNotCount, required this.durationMinutes});
  final DateTime periodStart;
  final int didCount;
  final int didNotCount;
  final int durationMinutes;

  factory TrendPoint.fromJson(Map<String, dynamic> json) => TrendPoint(
        periodStart: DateTime.parse(json['period_start'] as String),
        didCount: (json['did_count'] as num).toInt(),
        didNotCount: (json['did_not_count'] as num).toInt(),
        durationMinutes: (json['duration_minutes'] as num).toInt(),
      );
}

class PeriodSummary {
  const PeriodSummary({
    required this.didCount, required this.didNotCount, required this.totalDurationMinutes,
    required this.selfControlCount, required this.missedCount,
    this.selfControlRate, this.moodAverage,
  });
  final int didCount;
  final int didNotCount;
  final int totalDurationMinutes;
  final int selfControlCount;
  final int missedCount;
  final double? selfControlRate;
  final double? moodAverage;

  factory PeriodSummary.fromJson(Map<String, dynamic> json) => PeriodSummary(
        didCount: (json['did_count'] as num).toInt(),
        didNotCount: (json['did_not_count'] as num).toInt(),
        totalDurationMinutes: (json['total_duration_minutes'] as num).toInt(),
        selfControlCount: (json['self_control_count'] as num).toInt(),
        missedCount: (json['missed_count'] as num).toInt(),
        selfControlRate: (json['self_control_rate'] as num?)?.toDouble(),
        moodAverage: (json['mood_average'] as num?)?.toDouble(),
      );
}

class BehaviorStat {
  const BehaviorStat({
    required this.behaviorKey, required this.category, required this.didCount,
    required this.didNotCount, required this.durationMinutes,
    required this.previousDidCount, required this.previousDidNotCount,
    required this.previousDurationMinutes, required this.byTimeOfDay,
    required this.trend, this.lastOccurredAt,
  });
  final String behaviorKey;
  final String category;
  final int didCount;
  final int didNotCount;
  final int durationMinutes;
  final int previousDidCount;
  final int previousDidNotCount;
  final int previousDurationMinutes;
  final DateTime? lastOccurredAt;
  final TimeOfDayBreakdown byTimeOfDay;
  final List<TrendPoint> trend;

  int get totalCount => didCount + didNotCount;

  factory BehaviorStat.fromJson(Map<String, dynamic> json) => BehaviorStat(
        behaviorKey: json['behavior_key'] as String,
        category: json['category'] as String,
        didCount: (json['did_count'] as num).toInt(),
        didNotCount: (json['did_not_count'] as num).toInt(),
        durationMinutes: (json['duration_minutes'] as num).toInt(),
        previousDidCount: (json['previous_did_count'] as num).toInt(),
        previousDidNotCount: (json['previous_did_not_count'] as num).toInt(),
        previousDurationMinutes: (json['previous_duration_minutes'] as num).toInt(),
        lastOccurredAt: json['last_occurred_at'] == null
            ? null
            : DateTime.parse(json['last_occurred_at'] as String),
        byTimeOfDay: TimeOfDayBreakdown.fromJson(json['by_time_of_day'] as Map<String, dynamic>),
        trend: (json['trend'] as List<dynamic>)
            .map((item) => TrendPoint.fromJson(item as Map<String, dynamic>))
            .toList(),
      );
}

class PeriodStats {
  const PeriodStats({
    required this.type, required this.anchor, required this.start, required this.end,
    required this.previousStart, required this.previousEnd, required this.summary,
    required this.previous, required this.behaviors,
  });
  final String type;
  final DateTime anchor;
  final DateTime start;
  final DateTime end;
  final DateTime previousStart;
  final DateTime previousEnd;
  final PeriodSummary summary;
  final PeriodSummary previous;
  final List<BehaviorStat> behaviors;

  factory PeriodStats.fromJson(Map<String, dynamic> json) => PeriodStats(
        type: json['type'] as String,
        anchor: DateTime.parse(json['anchor'] as String),
        start: DateTime.parse(json['start'] as String),
        end: DateTime.parse(json['end'] as String),
        previousStart: DateTime.parse(json['previous_start'] as String),
        previousEnd: DateTime.parse(json['previous_end'] as String),
        summary: PeriodSummary.fromJson(json['summary'] as Map<String, dynamic>),
        previous: PeriodSummary.fromJson(json['previous'] as Map<String, dynamic>),
        behaviors: (json['behaviors'] as List<dynamic>)
            .map((item) => BehaviorStat.fromJson(item as Map<String, dynamic>))
            .toList(),
      );
}
```

`lib/data/summary_models.dart`：

```dart
class SummarySection {
  const SummarySection({required this.title, required this.body});
  final String title;
  final String body;

  factory SummarySection.fromJson(Map<String, dynamic> json) =>
      SummarySection(title: json['title'] as String, body: json['body'] as String);
}

class Summary {
  const Summary({
    required this.periodType, required this.periodStart, required this.content,
    required this.model, required this.generatedAt, required this.stale,
    this.sections = const [],
  });
  final String periodType;
  final DateTime periodStart;
  final String content;
  final String model;
  final DateTime generatedAt;
  final bool stale;
  final List<SummarySection> sections;

  factory Summary.fromJson(Map<String, dynamic> json) => Summary(
        periodType: json['period_type'] as String,
        periodStart: DateTime.parse(json['period_start'] as String),
        content: json['content'] as String,
        model: json['model'] as String,
        generatedAt: DateTime.parse(json['generated_at'] as String),
        stale: json['stale'] as bool? ?? false,
        sections: (json['sections'] as List<dynamic>? ?? const [])
            .map((item) => SummarySection.fromJson(item as Map<String, dynamic>))
            .toList(),
      );
}
```

- [x] **Step 4: 运行确认通过**

```bash
cd client && flutter test test/day_view_model_test.dart test/period_stats_model_test.dart test/summary_sections_test.dart
```

- [x] **Step 5: 提交**

```bash
git add lib/data/stats_models.dart lib/data/summary_models.dart test/day_view_model_test.dart test/period_stats_model_test.dart test/summary_sections_test.dart
git commit -m "feat(client): add day view and period stats models"
```

---

## Task 2: 仓库层

**Files:**
- Rewrite: `client/lib/data/stats_repository.dart`
- Modify: `client/lib/data/entries_repository.dart`
- Modify: `client/lib/data/summary_repository.dart`
- Rewrite: `client/test/stats_repository_test.dart`
- Modify: `client/test/repositories_test.dart`

- [x] **Step 1: 写失败测试**

`test/stats_repository_test.dart` 用 `_FakeAdapter`（同现有文件），断言：

```dart
test('parses day view', () async {
  final repo = HttpStatsRepository(ApiClient(baseUrl: 'http://test', store: InMemoryTokenStore()));
  // adapter returns the day JSON from Task 1
  final view = await repo.day(DateTime(2026, 11, 18));
  expect(view.timeline.single.title, '壶铃');
});

test('sends period type and anchor', () async {
  // adapter asserts options.queryParameters['type'] == 'week'
  // and ['anchor'] == '2026-11-18', returns period JSON
  final stats = await repo.period('week', DateTime(2026, 11, 18));
  expect(stats.behaviors.single.behaviorKey, '刷短视频');
});
```

`test/repositories_test.dart` 增加：

```dart
test('reparse sends POST and parses entry', () async {
  // adapter asserts method POST and path '/api/v1/entries/e1/reparse'
  final entry = await repo.reparse('e1');
  expect(entry.id, 'e1');
});
```

`test/summary_repository_test.dart` 增加 `generate` 的断言：

```dart
test('generate posts period_type/period_start/force', () async {
  // adapter asserts body
  final summary = await repo.generate('week', DateTime(2026, 11, 16), force: true);
  expect(summary.sections, hasLength(2));
});
```

- [x] **Step 2: 实现**

`stats_repository.dart`：

```dart
abstract class StatsRepository {
  Future<DayView> day(DateTime date);
  Future<PeriodStats> period(String type, DateTime anchor);
}

class HttpStatsRepository implements StatsRepository {
  HttpStatsRepository(this._api);
  final ApiClient _api;

  @override
  Future<DayView> day(DateTime date) async {
    final json = await _api.get('/api/v1/stats/day', query: {'date': DateFormat('yyyy-MM-dd').format(date)});
    return DayView.fromJson(json);
  }

  @override
  Future<PeriodStats> period(String type, DateTime anchor) async {
    final json = await _api.get('/api/v1/stats/period', query: {
      'type': type,
      'anchor': DateFormat('yyyy-MM-dd').format(anchor),
    });
    return PeriodStats.fromJson(json);
  }
}
```

`entries_repository.dart` 增加：

```dart
Future<Entry> reparse(String entryId);

@override
Future<Entry> reparse(String entryId) async {
  final json = await _api.post('/api/v1/entries/$entryId/reparse');
  return Entry.fromJson(json);
}
```

`summary_repository.dart`：

```dart
abstract class SummaryRepository {
  Future<Summary> generate(String periodType, DateTime periodStart, {bool force = false});
}

class HttpSummaryRepository implements SummaryRepository {
  HttpSummaryRepository(this._api);
  final ApiClient _api;

  @override
  Future<Summary> generate(String periodType, DateTime periodStart, {bool force = false}) async {
    final json = await _api.post('/api/v1/summaries/generate', data: {
      'period_type': periodType,
      'period_start': DateFormat('yyyy-MM-dd').format(periodStart),
      'force': force,
    });
    return Summary.fromJson(json);
  }
}
```

- [x] **Step 3: 运行测试**

```bash
cd client && flutter test test/stats_repository_test.dart test/repositories_test.dart test/summary_repository_test.dart
```

- [x] **Step 4: 提交**

```bash
git add lib/data/stats_repository.dart lib/data/entries_repository.dart lib/data/summary_repository.dart test/stats_repository_test.dart test/repositories_test.dart test/summary_repository_test.dart
git commit -m "feat(client): add day/period stats and review repositories"
```

---

## Task 3: 时间/分组工具

**Files:**
- Create: `client/lib/features/day/day_time.dart`
- Create: `client/test/day_time_test.dart`

- [x] **Step 1: 测试**

覆盖：
- `minute` + exact → `10:24`。
- `hour` + exact → `10 点左右`。
- `period` + morning → `上午`。
- `period` + unknown → `未注明`。
- `day` → `当天`。
- `groupOf`：explicit morning/evening；exact 22:30 → evening；unknown → unknown；hour 04:59 → night、05:00 → morning。
- `durationLabel(30)` → `30 分钟`；`75` → `1 小时 15 分钟`；`120` → `2 小时`；`null` → `''`。

- [x] **Step 2: 实现**

`day_time.dart`：

```dart
String timeLabel(TimelineActivity activity) {
  final local = activity.occurredAt.toLocal();
  switch (activity.timePrecision) {
    case 'minute':
      return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    case 'hour':
      return '${local.hour} 点左右';
    case 'period':
      return _periodLabel(activity.timeOfDay);
    case 'day':
      return '当天';
    default:
      return '未注明';
  }
}

String _periodLabel(String timeOfDay) {
  switch (timeOfDay) {
    case 'morning': return '上午';
    case 'afternoon': return '下午';
    case 'evening': return '晚上';
    case 'night': return '夜里';
    default: return '未注明';
  }
}

String groupOf(TimelineActivity activity) {
  if (const ['morning', 'afternoon', 'evening', 'night'].contains(activity.timeOfDay)) {
    return activity.timeOfDay;
  }
  if (activity.timeOfDay == 'unknown' || activity.timePrecision == 'day') {
    return 'unknown';
  }
  final hour = activity.occurredAt.toLocal().hour;
  if (hour >= 5 && hour < 12) return 'morning';
  if (hour >= 12 && hour < 18) return 'afternoon';
  if (hour >= 18 && hour < 23) return 'evening';
  return 'night';
}

String durationLabel(int? minutes) {
  if (minutes == null) return '';
  if (minutes < 60) return '$minutes 分钟';
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return rest == 0 ? '$hours 小时' : '$hours 小时 $rest 分钟';
}
```

- [x] **Step 3: 运行 + 提交**

```bash
cd client && flutter test test/day_time_test.dart
git add lib/features/day/day_time.dart test/day_time_test.dart
git commit -m "feat(client): add timeline time and grouping helpers"
```

---

## Task 4: 状态层

**Files:**
- Modify: `client/lib/state/providers.dart`
- Rewrite: `client/test/today_controller_test.dart`
- Create: `client/test/period_query_test.dart`

- [x] **Step 1: 测试**

- `dayViewProvider(DayKey(date))` loads `DayView`; `send` creates entry, reloads, returns entry; `reparse` calls repo then reloads.
- Failure on reload keeps previous value.
- `periodQueryProvider` initial week/today; `periodStatsProvider` calls repo with the query.
- `PeriodQuery.previous/next/reset` adjust anchor (week ±7, month ±1 month, year ±1 year; day ±1).

- [x] **Step 2: 实现**

`providers.dart`:

```dart
final tokenStoreProvider = ...; // keep
final apiClientProvider = ...; // keep
final authRepositoryProvider = ...; // keep
final entriesRepositoryProvider = ...; // keep
final statsRepositoryProvider = ...; // keep until Task 8
final summaryRepositoryProvider = ...; // keep

final dayPeriodRepositoryProvider = Provider<DayPeriodRepository>((ref) {
  return HttpDayPeriodRepository(ref.watch(apiClientProvider));
});

final dayViewProvider = AsyncNotifierProvider.family<DayViewController, DayView, DateTime>(
  DayViewController.new,
);

class DayViewController extends FamilyAsyncNotifier<DayView, DateTime> {
  @override
  Future<DayView> build(DateTime date) {
    return ref.watch(dayPeriodRepositoryProvider).day(date);
  }

  Future<Entry> send(String text, {String? requestId}) async {
    final entry = await ref.read(entriesRepositoryProvider).create(text, requestId: requestId);
    ref.invalidateSelf();
    await future;
    return entry;
  }

  Future<void> reparse(String entryId) async {
    await ref.read(entriesRepositoryProvider).reparse(entryId);
    ref.invalidateSelf();
    await future;
  }

  Future<void> reload() async {
    ref.invalidateSelf();
    await future;
  }
}

class PeriodQuery {
  const PeriodQuery({required this.type, required this.anchor});
  final String type; // day|week|month|year
  final DateTime anchor;

  PeriodQuery copyWith({String? type, DateTime? anchor}) =>
      PeriodQuery(type: type ?? this.type, anchor: anchor ?? this.anchor);
}

final periodQueryProvider = StateProvider<PeriodQuery>(
  (ref) => PeriodQuery(type: 'week', anchor: _today()),
);

final periodStatsProvider = FutureProvider.autoDispose<PeriodStats>((ref) {
  final query = ref.watch(periodQueryProvider);
  if (query.type == 'day') {
    throw UnsupportedError('day uses dayViewProvider');
  }
  return ref.watch(dayPeriodRepositoryProvider).period(query.type, query.anchor);
});
```

`_today()` returns `DateTime.now()` without time.

> Riverpod 2.6: `FamilyAsyncNotifier` may be `AsyncNotifierProvider.family<..., DateTime>` with `AsyncNotifier`? Use the existing Riverpod version's API. If `FamilyAsyncNotifier` isn't available, use `AsyncNotifierProvider.family` with `build(DateTime arg)` — check the installed version. The implementer should follow the existing `AsyncNotifier` style and compile.

- [x] **Step 3: 运行 + 提交**

```bash
cd client && flutter test test/today_controller_test.dart test/period_query_test.dart
git add lib/state/providers.dart test/today_controller_test.dart test/period_query_test.dart
git commit -m "feat(client): add day view and period query state"
```

---

## Task 5: 共享日视图 + 今日页

**Files:**
- Create: `client/lib/features/day/day_view.dart`
- Create: `client/lib/features/day/timeline.dart`
- Rewrite: `client/lib/features/today/today_page.dart`
- Modify: `client/lib/features/today/composer.dart`
- Rewrite: `client/test/today_page_test.dart`

- [x] **Step 0: 修正 provider 生命周期与 send 语义**

  - `dayViewProvider` 改为 `AsyncNotifierProvider.autoDispose.family<DayViewController, DayView, DayKey>`，notifier 基类改为 `AutoDisposeFamilyAsyncNotifier<DayView, DayKey>`；避免跨日缓存陈旧和按天无限增长。
  - `send`：`ref.invalidateSelf(); try { await future; } catch (_) {}`，创建成功即返回 entry；刷新失败由 AsyncValue 呈现，不把「已保存」误报成发送失败。
  - Task 4 测试加 `container.listen(dayViewProvider(key), (_, __) {})`，防止 autoDispose 在断言前释放。

- [x] **Step 1: 设计**

`DayViewBody` 接收 `DayView`、`showComposer`、`onSend`、`onReparse`；渲染：
- 小结：`{did} 次 · {didNot} 次忍住 · {minutes} 分钟 · 情绪 {mood}`（0/空时省略）。
- 时间线分组：上午/下午/晚上/夜里/未注明；`groupOf` 排序。
- 行：时间（minute/hour 才显示）、标题、右侧时长或「忍住」；meta `分类 · outcomes · 记录于`；原话最多 2 行。
- 待解析行：「未解析 / 没识别出行为」+ 原话 +「重新解析」按钮（`Key('reparse-${entry.id}')`）。
- 空态：「今天还没有记录，说一句吧」。
- 加载/错误/重试。

`TodayPage`：`dayViewProvider(DayKey(DateTime.now()))` + appbar（统计/设置）+ `DayViewBody` + `Composer`；发送后 reload 并滚到底；回填提示（SnackBar「已记到 11/17」+「查看」→ `/stats?tab=day&date=...`）。`Composer` 改为接收 `onSend` 回调（`Future<Entry> Function(String text, {String? requestId})`），更新 `composer_test.dart` 的 fake。

- [x] **Step 2: Widget 测试**

- 加载后显示小结和活动标题。
- did_not 行显示「忍住」。
- 待解析行显示原话和重新解析按钮；点击调用 controller。
- 空态/错误态。
- 发送成功后列表刷新（fake repo）。
- 回填：create 返回 occurred_at 昨天的 entry，SnackBar 出现「已记到」。

- [x] **Step 3: 实现 + 运行 + 提交**

```bash
cd client && flutter test test/today_page_test.dart
git add lib/features/day lib/features/today test/today_page_test.dart
git commit -m "feat(client): rebuild today page as behavior timeline"
```

---

## Task 6: 统计页

**Files:**
- Rewrite: `client/lib/features/stats/stats_page.dart`
- Create: `client/lib/features/stats/period_widgets.dart`（可选）
- Rewrite: `client/test/stats_page_test.dart`

- [x] **Step 1: 设计**

- AppBar：back + `统计` + ✨（周/日显示，月/年隐藏——原型为周全显示；按 spec 日/周/月显示，年隐藏）。
- Tabs：`日 / 周 / 月 / 年`（`Key('statsTab-{type}')`）。
- Range：`‹ label ›` + 「回到本周」（`Key('periodPrev')`/`periodNext`/`periodReset`）。
- 总览：`{did} 次 · {minutes} 分钟 · 自律 {self} · 情绪 {mood}` + 对比 `↑/↓/→`。
- 主卡：变化最大的 did 行为（候选 did>=2；分数 |did-prev|；正优先；0 退回最多；无候选空态）；`Key('heroBehavior')`；8 期柱图。
- 行为榜：行 `{name} {did} 次 · {duration}` + delta；`Key('behavior-{key}')`；点击打开详情。
- 克制：`克制 {didNot} 次 · 自律率 {rate}` + 行 `做了 X · 忍住 Y`。
- 日 tab：`dayViewProvider(DayKey(anchor))` 的共享日视图（无 composer）。
- 状态：loading skeleton / empty / error retry。

- [x] **Step 2: 测试**

- week fake returns behaviors; 主卡选 `刷短视频`（变化最大）；行为榜显示；点击行打开详情。
- tabs 切换到 day 显示日视图；月/年调用 period。
- range prev 改 label；reset 回本周。
- 空/错。

- [x] **Step 3: 实现 + 运行 + 提交**

```bash
cd client && flutter test test/stats_page_test.dart
git add lib/features/stats/stats_page.dart lib/features/stats/period_widgets.dart test/stats_page_test.dart
git commit -m "feat(client): rebuild stats page behavior-first"
```

---

## Task 7: 行为详情 + 复盘弹层

**Files:**
- Create: `client/lib/features/stats/behavior_detail_sheet.dart`
- Create: `client/lib/features/stats/review_sheet.dart`
- Create: `client/test/behavior_detail_sheet_test.dart`
- Create: `client/test/review_sheet_test.dart`

- [x] **Step 1: 行为详情**

- 标题 + 分类 chip；`{did} 次 · {minutes} 分钟` 或 `忍住 {didNot} 次`；delta。
- 8 期柱图（`fl_chart`），当前期高亮；首尾日期。
- `做了 X 次 · 忍住 Y 次`（Y=0 隐藏）。
- 时段分布：上午/下午/晚上/夜里 四根柱，按 `did+did_not` 次数；最高高亮；全 0 隐藏。
- 上次时间。

- [x] **Step 2: 复盘弹层**

- 标题 `本周复盘/本月复盘/11/18 复盘`；meta `生成于 ...`。
- 打开时调用 `summaryRepository.generate(type, start)`；loading/error。
- 按 `sections` 渲染五段；`sections` 为空时显示 `content` 纯文本。
- 建议段保留编号；`【下期观察】` 用高亮块。
- 「重新生成」`force=true`；422/502 文案；`stale` 提示。

- [x] **Step 3: 测试**

- 详情 sheet 显示次数/时长/时段分布。
- 复盘 sheet 五段标题；空 sections 纯文本；重新生成调用 force；422 显示提示。

- [x] **Step 4: 运行 + 提交**

```bash
cd client && flutter test test/behavior_detail_sheet_test.dart test/review_sheet_test.dart
git add lib/features/stats/behavior_detail_sheet.dart lib/features/stats/review_sheet.dart test/behavior_detail_sheet_test.dart test/review_sheet_test.dart
git commit -m "feat(client): add behavior detail and review sheets"
```

---

## Task 8: 清理 + 路由 + 文档 + 全量验证

**Files:**
- Delete: old `client/lib/data/stats_models.dart`, `client/lib/data/stats_repository.dart`
- Modify: `client/lib/state/providers.dart` (remove old `todayControllerProvider`/`weekStatsControllerProvider`/`statsRepositoryProvider`)
- Modify: `client/lib/data/summary_repository.dart` (remove `generateWeek`/`generateMonth` + fakes)
- Modify: `client/lib/app.dart`, `client/README.md`
- Modify/Delete: old tests (`stats_repository_test`, old `summary_repository_test` week/month cases, `today_controller_test`)

- [x] **Step 0: 清理旧模型/仓库/Provider**

  - 删除 `lib/data/stats_models.dart`、`lib/data/stats_repository.dart`；删除 `statsRepositoryProvider`、`weekStatsControllerProvider`、`todayControllerProvider`。
  - `SummaryRepository` 只保留 `generate`；删除 `generateWeek`/`generateMonth` 及 fakes。
  - 更新所有 import；确认没有文件同时 import `stats_models.dart` 和 `day_period_models.dart`（旧文件删除后 `PeriodSummary` 重名消失）。
  - 保留 `models.dart`（Entry/Activity）、`entries_repository.dart`（create/reparse）、`summary_repository.generate`。
  - 删除/重写旧测试；`flutter analyze` 必须无 unused import/undefined。

- [x] **Step 1: 路由**

`/stats` 支持查询参数 `tab=day&date=YYYY-MM-DD`；StatsPage 从 `GoRouterState.uri.queryParameters` 初始化 tab/anchor；`TodayPage` 的回填 SnackBar「查看」用 `context.go('/stats?tab=day&date=...')`。

- [x] **Step 2: README**

更新 `client/README.md`：今日页时间线、统计页行为优先、复盘五段、测试命令。

- [x] **Step 3: 全量**

```bash
cd client && flutter analyze && flutter test
```

Expected: analyze 无 errors/warnings；所有测试通过。

- [x] **Step 4: 提交**

```bash
git add lib/app.dart README.md
git commit -m "docs(client): document timeline stats and review"
```

---

## 自查（Spec 覆盖）

| Spec 章节 | Task |
| --- | --- |
| 5.x 今日页时间线/小结/待解析 | 5 |
| 6.1–6.6 统计页 tabs/总览/主卡/行为榜/克制 | 6 |
| 6.7 行为详情（趋势 + 时段） | 7 |
| 6.8 复盘弹层（五段） | 7 |
| 7.x API 契约 | 1–2 |
| 10 客户端架构 | 1–8 |
| 13.2 客户端测试 | 各 Task |

## 执行顺序

1 → 2 → 3 → 4 → 5 → 6 → 7 → 8。Task 1–4 可独立于 UI；Task 5 依赖 4；Task 6 依赖 4；Task 7 依赖 6。

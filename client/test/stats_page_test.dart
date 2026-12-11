import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/app.dart';
import 'package:record_myself/data/day_period_models.dart';
import 'package:record_myself/data/day_period_repository.dart';
import 'package:record_myself/data/summary_models.dart';
import 'package:record_myself/data/summary_repository.dart';
import 'package:record_myself/features/stats/period_widgets.dart';
import 'package:record_myself/features/stats/stats_logic.dart';
import 'package:record_myself/features/stats/stats_page.dart';
import 'package:record_myself/state/providers.dart';

const _emptyTimeOfDay = TimeOfDayBreakdown(
  morning: TimeOfDayCount(didCount: 0, didNotCount: 0, durationMinutes: 0),
  afternoon: TimeOfDayCount(didCount: 0, didNotCount: 0, durationMinutes: 0),
  evening: TimeOfDayCount(didCount: 0, didNotCount: 0, durationMinutes: 0),
  night: TimeOfDayCount(didCount: 0, didNotCount: 0, durationMinutes: 0),
  unknown: TimeOfDayCount(didCount: 0, didNotCount: 0, durationMinutes: 0),
);

// Summary totals stay consistent with `_weekBehaviors` below:
// did = 4+4+2+2, didNot = 3+1, minutes = 360+300+60+20,
// selfControl + missed = didNot.
const _weekSummary = PeriodSummary(
  didCount: 12,
  didNotCount: 4,
  totalDurationMinutes: 740,
  selfControlCount: 3,
  missedCount: 1,
  selfControlRate: 0.75,
  moodAverage: 0.8,
);

const _weekPrevious = PeriodSummary(
  didCount: 7,
  didNotCount: 3,
  totalDurationMinutes: 600,
  selfControlCount: 2,
  missedCount: 1,
  selfControlRate: 0.6667,
  moodAverage: 0.6,
);

const _emptySummary = PeriodSummary(
  didCount: 0,
  didNotCount: 0,
  totalDurationMinutes: 0,
  selfControlCount: 0,
  missedCount: 0,
);

BehaviorStat _behavior({
  required String key,
  String category = '其他',
  int didCount = 0,
  int didNotCount = 0,
  int durationMinutes = 0,
  int previousDidCount = 0,
  int previousDidNotCount = 0,
  int previousDurationMinutes = 0,
  int trendLength = 8,
}) {
  return BehaviorStat(
    behaviorKey: key,
    category: category,
    didCount: didCount,
    didNotCount: didNotCount,
    durationMinutes: durationMinutes,
    previousDidCount: previousDidCount,
    previousDidNotCount: previousDidNotCount,
    previousDurationMinutes: previousDurationMinutes,
    byTimeOfDay: _emptyTimeOfDay,
    trend: [
      for (var index = 0; index < trendLength; index++)
        TrendPoint(
          periodStart: DateTime(2026, 9, 28 + index * 7),
          didCount: didCount,
          didNotCount: 0,
          durationMinutes: durationMinutes,
        ),
    ],
  );
}

final _weekBehaviors = <BehaviorStat>[
  _behavior(
    key: '刷短视频',
    category: '休息娱乐',
    didCount: 4,
    durationMinutes: 360,
    previousDidCount: 1,
    previousDurationMinutes: 240,
  ),
  _behavior(
    key: '工作',
    category: '工作',
    didCount: 4,
    durationMinutes: 300,
    previousDidCount: 4,
    previousDurationMinutes: 300,
  ),
  _behavior(
    key: '跑步',
    category: '运动',
    didCount: 2,
    durationMinutes: 60,
    previousDidCount: 2,
    previousDurationMinutes: 60,
  ),
  _behavior(
    key: '学习',
    category: '学习',
    didCount: 2,
    durationMinutes: 20,
  ),
  _behavior(
    key: '玩手机',
    category: '休息娱乐',
    didNotCount: 3,
    previousDidNotCount: 1,
  ),
  _behavior(
    key: '练英语',
    category: '学习',
    didNotCount: 1,
    previousDidNotCount: 2,
  ),
];

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

DateTime _periodStartOf(String type, DateTime date) {
  switch (type) {
    case 'week':
      return DateTime(date.year, date.month, date.day - (date.weekday - 1));
    case 'month':
      return DateTime(date.year, date.month);
    case 'year':
      return DateTime(date.year);
    default:
      return DateTime(date.year, date.month, date.day);
  }
}

DateTime _periodEndOf(String type, DateTime start) {
  switch (type) {
    case 'week':
      return DateTime(start.year, start.month, start.day + 6);
    case 'month':
      return DateTime(start.year, start.month + 1, 0);
    case 'year':
      return DateTime(start.year, 12, 31);
    default:
      return start;
  }
}

String _weekLabel(DateTime anchor) {
  final start = _periodStartOf('week', anchor);
  final end = _periodEndOf('week', start);
  return '${start.month}/${start.day} – ${end.month}/${end.day}';
}

String _dayLabel(DateTime date) {
  const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  return '${date.month}/${date.day} ${weekdays[date.weekday - 1]}';
}

PeriodStats _statsFor(
  String type,
  DateTime anchor, {
  PeriodSummary summary = _weekSummary,
  PeriodSummary previous = _weekPrevious,
  List<BehaviorStat> behaviors = const [],
}) {
  final start = _periodStartOf(type, anchor);
  final end = _periodEndOf(type, start);
  return PeriodStats(
    type: type,
    anchor: anchor,
    start: start,
    end: end,
    previousStart: start,
    previousEnd: end,
    summary: summary,
    previous: previous,
    behaviors: behaviors,
  );
}

DayView _dayView(DateTime date) {
  return DayView(
    date: date,
    didCount: 1,
    didNotCount: 0,
    totalDurationMinutes: 10,
    selfControlCount: 0,
    missedCount: 0,
    moodAverage: null,
    timeline: [
      TimelineActivity(
        id: 'a1',
        entryId: 'e1',
        occurredAt: DateTime(date.year, date.month, date.day, 10, 24),
        timePrecision: 'minute',
        timeOfDay: 'exact',
        title: '壶铃',
        behaviorKind: 'did',
        category: '运动',
        outcomes: const [],
        rawText: '做了十分钟的壶铃锻炼',
        inputAt: DateTime(date.year, date.month, date.day, 10, 24),
        durationMinutes: 10,
      ),
    ],
    pendingEntries: const [],
  );
}

DayView _emptyDayView(DateTime date) {
  return DayView(
    date: date,
    didCount: 0,
    didNotCount: 0,
    totalDurationMinutes: 0,
    selfControlCount: 0,
    missedCount: 0,
    timeline: const [],
    pendingEntries: const [],
  );
}

class _FakeDayPeriodRepository implements DayPeriodRepository {
  _FakeDayPeriodRepository({
    this.dayView,
    this.behaviors = const [],
    this.summary = _weekSummary,
    this.previous = _weekPrevious,
  });

  DayView? dayView;
  List<BehaviorStat> behaviors;
  PeriodSummary summary;
  PeriodSummary previous;
  Object? dayError;
  Object? periodError;

  final dayCalls = <DateTime>[];
  final periodCalls = <({String type, DateTime anchor})>[];

  @override
  Future<DayView> day(DateTime date) async {
    dayCalls.add(date);
    final error = dayError;
    if (error != null) throw error;
    return dayView ?? _emptyDayView(date);
  }

  @override
  Future<PeriodStats> period(String type, DateTime anchor) async {
    periodCalls.add((type: type, anchor: anchor));
    final error = periodError;
    if (error != null) throw error;
    return _statsFor(
      type,
      anchor,
      summary: summary,
      previous: previous,
      behaviors: behaviors,
    );
  }
}

/// Period repository whose responses are completed by the test, so a pending
/// or failing request can be observed frame by frame.
class _ControllablePeriodRepository implements DayPeriodRepository {
  final dayCalls = <DateTime>[];
  final periodCalls = <({String type, DateTime anchor})>[];
  final _pending = <Completer<PeriodStats>>[];

  @override
  Future<DayView> day(DateTime date) async {
    dayCalls.add(date);
    return _emptyDayView(date);
  }

  @override
  Future<PeriodStats> period(String type, DateTime anchor) {
    periodCalls.add((type: type, anchor: anchor));
    final completer = Completer<PeriodStats>();
    _pending.add(completer);
    return completer.future;
  }

  void completeWith(PeriodStats stats) => _pending.last.complete(stats);

  void failWith(Object error) => _pending.last.completeError(error);
}

class _FakeSummaryRepository implements SummaryRepository {
  final calls = <({String type, DateTime start, bool force})>[];

  @override
  Future<Summary> generate(
    String periodType,
    DateTime periodStart, {
    bool force = false,
  }) async {
    calls.add((type: periodType, start: periodStart, force: force));
    return Summary(
      periodType: periodType,
      periodStart: periodStart,
      content: '复盘内容',
      model: 'deepseek-chat',
      generatedAt: DateTime(2026, 11, 18, 10, 30),
      stale: false,
    );
  }
}

String _isoDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

Future<void> _pump(
  WidgetTester tester,
  DayPeriodRepository repo, {
  PeriodQuery? query,
  String? initialTab,
  String? initialDate,
  VoidCallback? onGoToday,
  SummaryRepository? summaryRepository,
}) async {
  // Phone width exercises the real wrapping; a tall surface keeps the whole
  // stats column mounted so assertions do not depend on lazy list building.
  tester.view.physicalSize = const Size(390, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final overrides = <Override>[
    dayPeriodRepositoryProvider.overrideWithValue(repo),
  ];
  if (summaryRepository != null) {
    overrides.add(
      summaryRepositoryProvider.overrideWithValue(summaryRepository),
    );
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        home: StatsPage(
          // `query` predates the route params; translate it so existing
          // scenarios keep seeding the same tab/anchor through the new path.
          initialTab: initialTab ?? query?.type,
          initialDate:
              initialDate ?? (query == null ? null : _isoDate(query.anchor)),
          onGoToday: onGoToday,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('renders the week summary, hero, behavior list and self-control',
      (tester) async {
    final repo = _FakeDayPeriodRepository(behaviors: _weekBehaviors);
    await _pump(tester, repo);

    expect(find.textContaining('12 次 ↑5'), findsOneWidget);
    expect(find.textContaining('740 分钟 ↑140'), findsOneWidget);
    expect(find.textContaining('自律 3 ↑1'), findsOneWidget);
    expect(find.textContaining('情绪 0.8 ↑0.2'), findsOneWidget);

    final hero = find.byKey(const Key('heroBehavior'));
    expect(hero, findsOneWidget);
    expect(find.descendant(of: hero, matching: find.text('刷短视频')),
        findsOneWidget);
    expect(
      find.descendant(
        of: hero,
        matching: find.textContaining('4 次 · 360 分钟'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: hero,
        matching: find.textContaining('↑ 比上期多 3 次'),
      ),
      findsOneWidget,
    );

    expect(find.byKey(const Key('behavior-工作')), findsOneWidget);
    expect(find.byKey(const Key('behavior-玩手机')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('behavior-玩手机')),
        matching: find.textContaining('忍住 3 次'),
      ),
      findsOneWidget,
    );

    expect(find.textContaining('克制 4 次 · 自律率 75%'), findsOneWidget);
    expect(find.text('做了 0 · 忍住 3'), findsOneWidget);
    expect(find.text('做了 0 · 忍住 1'), findsOneWidget);
  });

  testWidgets('renders an 8-bar hero trend and highlights the last bar',
      (tester) async {
    final repo = _FakeDayPeriodRepository(behaviors: _weekBehaviors);
    await _pump(tester, repo);

    final chart = tester.widget<BarChart>(find.byType(BarChart));
    expect(chart.data.barGroups, hasLength(8));
    final primary = Theme.of(
      tester.element(find.byKey(const Key('heroBehavior'))),
    ).colorScheme.primary;
    expect(chart.data.barGroups.last.barRods.single.color, primary);
    expect(chart.data.barGroups.first.barRods.single.color, isNot(primary));
  });

  testWidgets('uses a 5-bar trend for the year view', (tester) async {
    const summary = PeriodSummary(
      didCount: 4,
      didNotCount: 0,
      totalDurationMinutes: 360,
      selfControlCount: 0,
      missedCount: 0,
      selfControlRate: null,
      moodAverage: null,
    );
    const previous = PeriodSummary(
      didCount: 1,
      didNotCount: 0,
      totalDurationMinutes: 240,
      selfControlCount: 0,
      missedCount: 0,
    );
    final repo = _FakeDayPeriodRepository(
      summary: summary,
      previous: previous,
      behaviors: [
        _behavior(
          key: '刷短视频',
          didCount: 4,
          durationMinutes: 360,
          previousDidCount: 1,
          previousDurationMinutes: 240,
          trendLength: 5,
        ),
      ],
    );
    await _pump(
      tester,
      repo,
      query: PeriodQuery(type: 'year', anchor: _today()),
    );

    final chart = tester.widget<BarChart>(find.byType(BarChart));
    expect(chart.data.barGroups, hasLength(5));
    final primary = Theme.of(
      tester.element(find.byKey(const Key('heroBehavior'))),
    ).colorScheme.primary;
    expect(chart.data.barGroups.last.barRods.single.color, primary);
  });

  testWidgets('opens the behavior detail sheet from a row', (tester) async {
    final repo = _FakeDayPeriodRepository(behaviors: _weekBehaviors);
    await _pump(tester, repo);

    await tester.tap(find.byKey(const Key('behavior-跑步')));
    await tester.pumpAndSettle();

    final sheet = find.byKey(const Key('behaviorDetail'));
    expect(sheet, findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('跑步')),
        findsOneWidget);
  });

  testWidgets('opens the detail sheet from the hero card', (tester) async {
    final repo = _FakeDayPeriodRepository(behaviors: _weekBehaviors);
    await _pump(tester, repo);

    await tester.tap(find.byKey(const Key('heroBehavior')));
    await tester.pumpAndSettle();

    final sheet = find.byKey(const Key('behaviorDetail'));
    expect(sheet, findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('刷短视频')),
        findsOneWidget);
  });

  testWidgets('day tab renders the day view without a period request',
      (tester) async {
    final today = _today();
    final repo = _FakeDayPeriodRepository(dayView: _dayView(today));
    await _pump(
      tester,
      repo,
      query: PeriodQuery(type: 'day', anchor: today),
    );

    expect(repo.dayCalls, [today]);
    expect(repo.periodCalls, isEmpty);
    expect(find.text(_dayLabel(today)), findsOneWidget);
    expect(find.text('壶铃'), findsOneWidget);
    expect(find.text('上午'), findsOneWidget);
  });

  testWidgets('day tab shows its own empty label', (tester) async {
    final today = _today();
    final repo = _FakeDayPeriodRepository(dayView: _emptyDayView(today));
    await _pump(
      tester,
      repo,
      query: PeriodQuery(type: 'day', anchor: today),
    );

    expect(find.text('这一天还没有记录'), findsOneWidget);
  });

  testWidgets('day tab shows an error and retries', (tester) async {
    final today = _today();
    final repo = _FakeDayPeriodRepository(dayView: _dayView(today));
    repo.dayError = Exception('boom');
    await _pump(
      tester,
      repo,
      query: PeriodQuery(type: 'day', anchor: today),
    );

    expect(find.text(_dayLabel(today)), findsOneWidget);
    expect(find.text('加载失败，请重试'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);

    repo.dayError = null;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();

    expect(find.text('壶铃'), findsOneWidget);
  });

  testWidgets('initialTab and initialDate open the day tab for that date',
      (tester) async {
    final date = DateTime(2026, 11, 18);
    final repo = _FakeDayPeriodRepository(dayView: _dayView(date));
    await _pump(
      tester,
      repo,
      initialTab: 'day',
      initialDate: '2026-11-18',
    );

    expect(repo.dayCalls, [date]);
    expect(repo.periodCalls, isEmpty);
    expect(tester.widget<StatsTabBar>(find.byType(StatsTabBar)).type, 'day');
    expect(find.text(_dayLabel(date)), findsOneWidget);
    expect(find.text('壶铃'), findsOneWidget);
  });

  testWidgets('invalid route params fall back to the current week',
      (tester) async {
    final repo = _FakeDayPeriodRepository(behaviors: _weekBehaviors);
    await _pump(tester, repo, initialTab: 'quarter', initialDate: '2026-13-40');

    expect(tester.widget<StatsTabBar>(find.byType(StatsTabBar)).type, 'week');
    expect(repo.dayCalls, isEmpty);
    expect(repo.periodCalls.single.type, 'week');
    expect(repo.periodCalls.single.anchor, _today());
  });

  testWidgets(
      'the app router lands /stats?tab=day&date=2026-11-18 on the day tab',
      (tester) async {
    tester.view.physicalSize = const Size(390, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final date = DateTime(2026, 11, 18);
    final repo = _FakeDayPeriodRepository(dayView: _dayView(date));
    final router = buildAppRouter(
      signedIn: true,
      initialLocation: '/stats?tab=day&date=2026-11-18',
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dayPeriodRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(repo.dayCalls, [date]);
    expect(repo.periodCalls, isEmpty);
    expect(tester.widget<StatsTabBar>(find.byType(StatsTabBar)).type, 'day');
    expect(find.text(_dayLabel(date)), findsOneWidget);
    expect(find.text('壶铃'), findsOneWidget);
  });

  testWidgets('month/year request the matching type and hide the review icon',
      (tester) async {
    final repo = _FakeDayPeriodRepository(behaviors: _weekBehaviors);
    await _pump(tester, repo);

    expect(find.byKey(const Key('reviewButton')), findsOneWidget);

    await tester.tap(find.byKey(const Key('statsTab-month')));
    await tester.pumpAndSettle();
    expect(repo.periodCalls.last.type, 'month');
    expect(find.byKey(const Key('reviewButton')), findsOneWidget);

    await tester.tap(find.byKey(const Key('statsTab-year')));
    await tester.pumpAndSettle();
    expect(repo.periodCalls.last.type, 'year');
    expect(find.byKey(const Key('reviewButton')), findsNothing);
  });

  testWidgets('review icon opens the sheet with the period type and start',
      (tester) async {
    final today = _today();
    final summaryRepo = _FakeSummaryRepository();
    final repo = _FakeDayPeriodRepository(behaviors: _weekBehaviors);
    await _pump(
      tester,
      repo,
      query: PeriodQuery(type: 'week', anchor: today),
      summaryRepository: summaryRepo,
    );

    await tester.tap(find.byKey(const Key('reviewButton')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('reviewSheet')), findsOneWidget);
    expect(summaryRepo.calls.single.type, 'week');
    expect(summaryRepo.calls.single.start, _periodStartOf('week', today));

    await tester.tap(find.byKey(const Key('reviewClose')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reviewSheet')), findsNothing);

    await tester.tap(find.byKey(const Key('statsTab-month')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reviewButton')));
    await tester.pumpAndSettle();

    expect(summaryRepo.calls.last.type, 'month');
    expect(summaryRepo.calls.last.start, DateTime(today.year, today.month));
  });

  testWidgets('day review uses the day view date', (tester) async {
    final today = _today();
    final summaryRepo = _FakeSummaryRepository();
    final repo = _FakeDayPeriodRepository(dayView: _dayView(today));
    await _pump(
      tester,
      repo,
      query: PeriodQuery(type: 'day', anchor: today),
      summaryRepository: summaryRepo,
    );

    await tester.tap(find.byKey(const Key('reviewButton')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('reviewSheet')), findsOneWidget);
    expect(summaryRepo.calls.single.type, 'day');
    expect(
      summaryRepo.calls.single.start,
      DateTime(today.year, today.month, today.day),
    );
  });

  testWidgets('month navigation updates the label and query', (tester) async {
    final today = _today();
    final repo = _FakeDayPeriodRepository(behaviors: _weekBehaviors);
    await _pump(
      tester,
      repo,
      query: PeriodQuery(type: 'month', anchor: today),
    );

    expect(find.text('${today.year} 年 ${today.month} 月'), findsOneWidget);

    await tester.tap(find.byKey(const Key('periodPrev')));
    await tester.pumpAndSettle();

    final shifted = repo.periodCalls.last.anchor;
    final expected = DateTime(today.year, today.month - 1);
    expect(repo.periodCalls.last.type, 'month');
    expect(shifted.year, expected.year);
    expect(shifted.month, expected.month);
    expect(find.text('${expected.year} 年 ${expected.month} 月'), findsOneWidget);

    await tester.tap(find.byKey(const Key('periodNext')));
    await tester.pumpAndSettle();

    expect(find.text('${today.year} 年 ${today.month} 月'), findsOneWidget);
  });

  testWidgets('year navigation updates the label and query', (tester) async {
    final today = _today();
    final repo = _FakeDayPeriodRepository(behaviors: _weekBehaviors);
    await _pump(
      tester,
      repo,
      query: PeriodQuery(type: 'year', anchor: today),
    );

    expect(find.text('${today.year} 年'), findsOneWidget);

    await tester.tap(find.byKey(const Key('periodPrev')));
    await tester.pumpAndSettle();

    expect(repo.periodCalls.last.type, 'year');
    expect(repo.periodCalls.last.anchor.year, today.year - 1);
    expect(find.text('${today.year - 1} 年'), findsOneWidget);

    await tester.tap(find.byKey(const Key('periodNext')));
    await tester.pumpAndSettle();

    expect(find.text('${today.year} 年'), findsOneWidget);
  });

  testWidgets('range navigation shifts the week and reset returns to today',
      (tester) async {
    final today = _today();
    final repo = _FakeDayPeriodRepository();
    await _pump(
      tester,
      repo,
      query: PeriodQuery(type: 'week', anchor: today),
    );

    expect(find.text(_weekLabel(today)), findsOneWidget);
    expect(find.byKey(const Key('periodReset')), findsNothing);
    expect(
      tester.widget<IconButton>(find.byKey(const Key('periodNext'))).onPressed,
      isNull,
    );

    await tester.tap(find.byKey(const Key('periodPrev')));
    await tester.pumpAndSettle();

    final previousWeek = DateTime(today.year, today.month, today.day - 7);
    expect(repo.periodCalls.last.anchor, previousWeek);
    expect(find.text(_weekLabel(previousWeek)), findsOneWidget);
    expect(find.byKey(const Key('periodReset')), findsOneWidget);
    expect(
      tester.widget<IconButton>(find.byKey(const Key('periodNext'))).onPressed,
      isNotNull,
    );

    await tester.tap(find.byKey(const Key('periodReset')));
    await tester.pumpAndSettle();

    expect(repo.periodCalls.last.anchor, today);
    expect(find.text(_weekLabel(today)), findsOneWidget);
    expect(find.byKey(const Key('periodReset')), findsNothing);
  });

  testWidgets('switching tabs keeps an anchor from three days ago',
      (tester) async {
    final today = _today();
    final anchor = DateTime(today.year, today.month, today.day - 3);
    final repo = _FakeDayPeriodRepository(
      dayView: _dayView(anchor),
      behaviors: _weekBehaviors,
    );
    await _pump(
      tester,
      repo,
      query: PeriodQuery(type: 'week', anchor: anchor),
    );

    await tester.tap(find.byKey(const Key('statsTab-month')));
    await tester.pumpAndSettle();
    expect(repo.periodCalls.last.type, 'month');
    expect(repo.periodCalls.last.anchor, anchor);

    await tester.tap(find.byKey(const Key('statsTab-year')));
    await tester.pumpAndSettle();
    expect(repo.periodCalls.last.type, 'year');
    expect(repo.periodCalls.last.anchor, anchor);

    await tester.tap(find.byKey(const Key('statsTab-day')));
    await tester.pumpAndSettle();
    expect(repo.dayCalls, [anchor]);
    expect(find.text(_dayLabel(anchor)), findsOneWidget);
  });

  testWidgets('switching from week to day keeps the anchor and stops period calls',
      (tester) async {
    final today = _today();
    final repo = _FakeDayPeriodRepository(
      dayView: _dayView(today),
      behaviors: _weekBehaviors,
    );
    await _pump(
      tester,
      repo,
      query: PeriodQuery(type: 'week', anchor: today),
    );
    final periodCallsAfterWeek = repo.periodCalls.length;

    await tester.tap(find.byKey(const Key('statsTab-day')));
    await tester.pumpAndSettle();

    expect(repo.dayCalls, [today]);
    expect(repo.periodCalls.length, periodCallsAfterWeek);
    expect(find.text('壶铃'), findsOneWidget);
  });

  testWidgets('renders 自律率 — when no self-control samples exist',
      (tester) async {
    const summary = PeriodSummary(
      didCount: 2,
      didNotCount: 0,
      totalDurationMinutes: 60,
      selfControlCount: 0,
      missedCount: 0,
      selfControlRate: null,
      moodAverage: null,
    );
    const previous = PeriodSummary(
      didCount: 1,
      didNotCount: 0,
      totalDurationMinutes: 30,
      selfControlCount: 0,
      missedCount: 0,
    );
    final repo = _FakeDayPeriodRepository(
      summary: summary,
      previous: previous,
      behaviors: [
        _behavior(
          key: '跑步',
          category: '运动',
          didCount: 2,
          durationMinutes: 60,
          previousDidCount: 1,
          previousDurationMinutes: 30,
        ),
      ],
    );
    await _pump(tester, repo);

    expect(find.textContaining('克制 0 次 · 自律率 —'), findsOneWidget);
    expect(find.textContaining('自律率 —'), findsOneWidget);
    expect(find.textContaining('情绪 —'), findsOneWidget);
    expect(find.text('本期没有克制的记录'), findsOneWidget);
  });

  testWidgets('renders a mixed did/did_not self-control row', (tester) async {
    const summary = PeriodSummary(
      didCount: 2,
      didNotCount: 3,
      totalDurationMinutes: 60,
      selfControlCount: 3,
      missedCount: 0,
      selfControlRate: 1.0,
      moodAverage: null,
    );
    const previous = PeriodSummary(
      didCount: 0,
      didNotCount: 2,
      totalDurationMinutes: 0,
      selfControlCount: 1,
      missedCount: 1,
      selfControlRate: 0.5,
    );
    final repo = _FakeDayPeriodRepository(
      summary: summary,
      previous: previous,
      behaviors: [
        _behavior(
          key: '玩手机',
          category: '休息娱乐',
          didCount: 2,
          didNotCount: 3,
          durationMinutes: 60,
          previousDidNotCount: 2,
        ),
      ],
    );
    await _pump(tester, repo);

    expect(find.textContaining('克制 3 次 · 自律率 100%'), findsOneWidget);
    expect(find.text('做了 2 · 忍住 3'), findsOneWidget);

    // Self-control rows use the hollow `did_not` dot even when the behavior
    // was also done (spec §11.2).
    final dot = tester.widget<Container>(
      find.descendant(
        of: find.byKey(const Key('selfControl-玩手机')),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Container &&
              widget.decoration is BoxDecoration &&
              (widget.decoration! as BoxDecoration).shape == BoxShape.circle,
        ),
      ),
    );
    final decoration = dot.decoration! as BoxDecoration;
    expect(decoration.color, Colors.transparent);
    expect(decoration.border, isNotNull);
  });

  testWidgets('does not show a hero for a single occurrence', (tester) async {
    const summary = PeriodSummary(
      didCount: 1,
      didNotCount: 0,
      totalDurationMinutes: 30,
      selfControlCount: 0,
      missedCount: 0,
      selfControlRate: null,
      moodAverage: null,
    );
    const previous = PeriodSummary(
      didCount: 0,
      didNotCount: 0,
      totalDurationMinutes: 0,
      selfControlCount: 0,
      missedCount: 0,
    );
    final repo = _FakeDayPeriodRepository(
      summary: summary,
      previous: previous,
      behaviors: [
        _behavior(
          key: '跑步',
          category: '运动',
          didCount: 1,
          durationMinutes: 30,
        ),
      ],
    );
    await _pump(tester, repo);

    final hero = find.byKey(const Key('heroBehavior'));
    expect(hero, findsOneWidget);
    expect(find.text('本期没有「做了」的记录'), findsOneWidget);
    expect(find.descendant(of: hero, matching: find.text('跑步')), findsNothing);
  });

  testWidgets('shows the empty period state with a Today CTA', (tester) async {
    var wentToday = false;
    final repo = _FakeDayPeriodRepository(
      summary: _emptySummary,
      previous: _emptySummary,
    );
    await _pump(tester, repo, onGoToday: () => wentToday = true);

    expect(find.text('这段时间还没有记录'), findsOneWidget);
    expect(find.text('去记一笔'), findsOneWidget);
    expect(find.byKey(const Key('heroBehavior')), findsNothing);

    await tester.tap(find.byKey(const Key('goTodayButton')));
    await tester.pumpAndSettle();

    expect(wentToday, isTrue);
  });

  testWidgets('shows an error state and retries', (tester) async {
    final repo = _FakeDayPeriodRepository()..periodError = Exception('boom');
    await _pump(tester, repo);

    expect(find.text('加载失败，请重试'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);

    repo.periodError = null;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();

    expect(find.textContaining('12 次 ↑5'), findsOneWidget);
  });

  testWidgets('shows a skeleton while the first period request is loading',
      (tester) async {
    final repository = _ControllablePeriodRepository();
    await _pump(tester, repository);

    expect(find.byKey(const Key('statsSkeleton')), findsOneWidget);
    expect(find.textContaining('12 次'), findsNothing);

    repository.completeWith(
      _statsFor(
        'week',
        _today(),
        summary: _weekSummary,
        previous: _weekPrevious,
        behaviors: _weekBehaviors,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('statsSkeleton')), findsNothing);
    expect(find.textContaining('12 次 ↑5'), findsOneWidget);
  });

  testWidgets('drops stale data and uses the new label when the range changes',
      (tester) async {
    final today = _today();
    final repository = _ControllablePeriodRepository();
    await _pump(
      tester,
      repository,
      query: PeriodQuery(type: 'week', anchor: today),
    );
    repository.completeWith(
      _statsFor(
        'week',
        today,
        summary: _weekSummary,
        previous: _weekPrevious,
        behaviors: _weekBehaviors,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('12 次 ↑5'), findsOneWidget);

    await tester.tap(find.byKey(const Key('periodPrev')));
    await tester.pumpAndSettle();

    final previousWeek = DateTime(today.year, today.month, today.day - 7);
    expect(find.text(_weekLabel(previousWeek)), findsOneWidget);
    expect(find.byKey(const Key('statsSkeleton')), findsOneWidget);
    expect(find.textContaining('12 次'), findsNothing);
    expect(find.textContaining('740 分钟'), findsNothing);

    const weekBSummary = PeriodSummary(
      didCount: 3,
      didNotCount: 0,
      totalDurationMinutes: 45,
      selfControlCount: 0,
      missedCount: 0,
      selfControlRate: null,
      moodAverage: 0.4,
    );
    const weekBPrevious = PeriodSummary(
      didCount: 2,
      didNotCount: 0,
      totalDurationMinutes: 30,
      selfControlCount: 0,
      missedCount: 0,
      selfControlRate: null,
      moodAverage: 0.2,
    );
    repository.completeWith(
      _statsFor(
        'week',
        previousWeek,
        summary: weekBSummary,
        previous: weekBPrevious,
        behaviors: [
          _behavior(
            key: '跑步',
            category: '运动',
            didCount: 3,
            durationMinutes: 45,
            previousDidCount: 2,
            previousDurationMinutes: 30,
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('statsSkeleton')), findsNothing);
    expect(find.textContaining('45 分钟 ↑15'), findsOneWidget);
    expect(find.textContaining('12 次'), findsNothing);
  });

  testWidgets('shows error and retry when a later period request fails',
      (tester) async {
    final today = _today();
    final repository = _ControllablePeriodRepository();
    await _pump(
      tester,
      repository,
      query: PeriodQuery(type: 'week', anchor: today),
    );
    repository.completeWith(
      _statsFor(
        'week',
        today,
        summary: _weekSummary,
        previous: _weekPrevious,
        behaviors: _weekBehaviors,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('12 次 ↑5'), findsOneWidget);

    await tester.tap(find.byKey(const Key('periodPrev')));
    await tester.pumpAndSettle();
    repository.failWith(Exception('boom'));
    await tester.pumpAndSettle();

    expect(find.text('加载失败，请重试'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.textContaining('12 次'), findsNothing);
    // The stale value must not trigger the same-period refresh snackbar.
    expect(find.text('刷新失败，显示上次数据'), findsNothing);

    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();

    final previousWeek = DateTime(today.year, today.month, today.day - 7);
    expect(repository.periodCalls.last.anchor, previousWeek);
    expect(find.byKey(const Key('statsSkeleton')), findsOneWidget);

    repository.completeWith(
      _statsFor(
        'week',
        previousWeek,
        summary: const PeriodSummary(
          didCount: 2,
          didNotCount: 0,
          totalDurationMinutes: 30,
          selfControlCount: 0,
          missedCount: 0,
          selfControlRate: null,
          moodAverage: null,
        ),
        previous: const PeriodSummary(
          didCount: 1,
          didNotCount: 0,
          totalDurationMinutes: 15,
          selfControlCount: 0,
          missedCount: 0,
        ),
        behaviors: [
          _behavior(
            key: '跑步',
            category: '运动',
            didCount: 2,
            durationMinutes: 30,
            previousDidCount: 1,
            previousDurationMinutes: 15,
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('30 分钟 ↑15'), findsOneWidget);
  });

  testWidgets('back button invokes the callback', (tester) async {
    var backed = false;
    final repo = _FakeDayPeriodRepository();
    tester.view.physicalSize = const Size(390, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dayPeriodRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(home: StatsPage(onBack: () => backed = true)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(BackButton));
    expect(backed, isTrue);
  });

  group('pickHeroBehavior', () {
    test('prefers the largest absolute change among did >= 2', () {
      final behaviors = [
        _behavior(key: '跑步', didCount: 2, previousDidCount: 2),
        _behavior(key: '刷短视频', didCount: 4, previousDidCount: 1),
      ];
      expect(pickHeroBehavior(behaviors)?.behaviorKey, '刷短视频');
    });

    test('returns null when no behavior reaches did >= 2', () {
      expect(
        pickHeroBehavior([
          _behavior(key: '跑步', didCount: 1, previousDidCount: 0),
        ]),
        isNull,
      );
    });

    test('falls back to the larger candidate when all changes are zero', () {
      final behaviors = [
        _behavior(
          key: '跑步',
          didCount: 2,
          durationMinutes: 60,
          previousDidCount: 2,
        ),
        _behavior(
          key: '工作',
          didCount: 4,
          durationMinutes: 300,
          previousDidCount: 4,
        ),
      ];
      expect(pickHeroBehavior(behaviors)?.behaviorKey, '工作');
    });

    test('returns null when nothing was done', () {
      expect(
        pickHeroBehavior([_behavior(key: '玩手机', didNotCount: 2)]),
        isNull,
      );
    });
  });
}

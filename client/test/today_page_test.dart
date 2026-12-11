import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/app.dart';
import 'package:record_myself/data/day_period_models.dart';
import 'package:record_myself/data/day_period_repository.dart';
import 'package:record_myself/data/entries_repository.dart';
import 'package:record_myself/data/models.dart';
import 'package:record_myself/features/today/today_page.dart';
import 'package:record_myself/state/providers.dart';

TimelineActivity _activity({
  String id = 'a1',
  String entryId = 'e1',
  String title = '壶铃',
  String behaviorKind = 'did',
  String category = '运动',
  List<String> outcomes = const [],
  String? valence,
  int? durationMinutes,
  String timePrecision = 'minute',
  String timeOfDay = 'exact',
  DateTime? occurredAt,
  DateTime? inputAt,
  String rawText = '做了十分钟的壶铃锻炼',
}) {
  return TimelineActivity(
    id: id,
    entryId: entryId,
    occurredAt: occurredAt ?? DateTime(2026, 11, 18, 10, 24),
    timePrecision: timePrecision,
    timeOfDay: timeOfDay,
    title: title,
    behaviorKind: behaviorKind,
    category: category,
    outcomes: outcomes,
    rawText: rawText,
    inputAt: inputAt ?? DateTime(2026, 11, 18, 10, 24),
    durationMinutes: durationMinutes,
    valence: valence,
  );
}

Activity _entryActivity({
  DateTime? occurredAt,
  String title = '跑步',
  int? durationMinutes = 30,
}) {
  return Activity(
    id: 'ea1',
    occurredAt: occurredAt ?? DateTime.now(),
    timeOfDay: 'exact',
    title: title,
    behaviorKind: 'did',
    category: '运动',
    tags: const [],
    components: const [],
    outcomes: const [],
    intensity: 'medium',
    source: 'ai',
    version: 1,
    timePrecision: 'minute',
    durationMinutes: durationMinutes,
  );
}

DayView _view({
  int didCount = 0,
  int didNotCount = 0,
  int totalDurationMinutes = 0,
  double? moodAverage,
  List<TimelineActivity> timeline = const [],
  List<PendingEntry> pendingEntries = const [],
}) {
  return DayView(
    date: DateTime(2026, 11, 18),
    didCount: didCount,
    didNotCount: didNotCount,
    totalDurationMinutes: totalDurationMinutes,
    selfControlCount: 0,
    missedCount: 0,
    selfControlRate: null,
    moodAverage: moodAverage,
    timeline: timeline,
    pendingEntries: pendingEntries,
  );
}

class _FakeDayPeriodRepository implements DayPeriodRepository {
  _FakeDayPeriodRepository(this.view);

  DayView view;
  Object? error;
  final dayCalls = <DateTime>[];

  @override
  Future<DayView> day(DateTime date) async {
    dayCalls.add(date);
    if (error != null) throw error!;
    return view;
  }

  @override
  Future<PeriodStats> period(String type, DateTime anchor) async {
    throw UnimplementedError();
  }
}

/// Day repository whose response the test completes explicitly, so the loading
/// skeleton can be observed before any data arrives.
class _CompleterDayPeriodRepository implements DayPeriodRepository {
  final dayCalls = <DateTime>[];
  final completer = Completer<DayView>();

  @override
  Future<DayView> day(DateTime date) {
    dayCalls.add(date);
    return completer.future;
  }

  @override
  Future<PeriodStats> period(String type, DateTime anchor) async {
    throw UnimplementedError();
  }
}

class _FakeEntriesRepository implements EntriesRepository {
  _FakeEntriesRepository(this.createdEntry, {this.reparseError});

  Entry createdEntry;
  final Object? reparseError;
  final created = <String>[];
  final requestIds = <String?>[];
  final reparsed = <String>[];

  @override
  Future<Entry> create(String text, {String? requestId}) async {
    created.add(text);
    requestIds.add(requestId);
    return createdEntry;
  }

  @override
  Future<Entry> reparse(String entryId) async {
    reparsed.add(entryId);
    if (reparseError != null) throw reparseError!;
    return createdEntry;
  }
}

/// Entries repository whose `create` completes only when the test says so.
class _CompleterEntriesRepository implements EntriesRepository {
  _CompleterEntriesRepository(this.entry);

  final Entry entry;
  final created = <String>[];
  final completer = Completer<Entry>();

  @override
  Future<Entry> create(String text, {String? requestId}) {
    created.add(text);
    return completer.future;
  }

  @override
  Future<Entry> reparse(String entryId) async => entry;
}

Entry _entry({List<Activity> activities = const [], String status = 'parsed'}) {
  return Entry(
    id: 'e-created',
    rawText: '刚跑步了',
    inputAt: DateTime.now(),
    status: status,
    activities: activities,
  );
}

Widget _wrap({
  required DayPeriodRepository dayRepo,
  EntriesRepository? entriesRepo,
  DateTime Function()? now,
}) {
  return ProviderScope(
    overrides: [
      dayPeriodRepositoryProvider.overrideWithValue(dayRepo),
      entriesRepositoryProvider.overrideWithValue(
        entriesRepo ?? _FakeEntriesRepository(_entry()),
      ),
    ],
    child: MaterialApp(home: TodayPage(now: now)),
  );
}

void main() {
  testWidgets('loads the summary, activities and 忍住 rows', (tester) async {
    final dayRepo = _FakeDayPeriodRepository(
      _view(
        didCount: 3,
        didNotCount: 1,
        totalDurationMinutes: 160,
        moodAverage: 0,
        timeline: [
          _activity(
            entryId: 'e1',
            title: '壶铃',
            durationMinutes: 10,
            outcomes: const ['感觉不错'],
            occurredAt: DateTime(2026, 11, 18, 10, 24),
          ),
          _activity(
            id: 'a2',
            entryId: 'e2',
            title: '没玩手机',
            behaviorKind: 'did_not',
            category: '休息娱乐',
            valence: 'positive',
            timePrecision: 'period',
            timeOfDay: 'morning',
            occurredAt: DateTime(2026, 11, 18, 8),
            inputAt: DateTime(2026, 11, 18, 9, 12),
            rawText: '早上没玩手机，忍住了',
          ),
        ],
      ),
    );
    await tester.pumpWidget(_wrap(dayRepo: dayRepo));
    await tester.pumpAndSettle();

    expect(find.textContaining('3 次'), findsOneWidget);
    expect(find.textContaining('1 次忍住'), findsOneWidget);
    expect(find.textContaining('160 分钟'), findsOneWidget);
    expect(find.textContaining('情绪 0.0'), findsOneWidget);
    expect(find.text('上午'), findsOneWidget);
    expect(find.text('壶铃'), findsOneWidget);
    expect(find.textContaining('10 分钟'), findsOneWidget);
    expect(find.text('没玩手机'), findsOneWidget);
    expect(find.text('忍住'), findsOneWidget);
    expect(find.textContaining('运动 · 感觉不错'), findsOneWidget);
    expect(find.textContaining('休息娱乐 · 自律'), findsOneWidget);
    expect(find.textContaining('记录于 09:12'), findsOneWidget);
    expect(find.textContaining('原话：做了十分钟的壶铃锻炼'), findsOneWidget);
  });

  testWidgets('shows a pending entry and reparses it', (tester) async {
    final dayRepo = _FakeDayPeriodRepository(
      _view(
        pendingEntries: [
          PendingEntry(
            id: 'p1',
            rawText: '明天打算跑步',
            inputAt: DateTime(2026, 11, 18, 13, 10),
            status: 'parsed',
          ),
        ],
      ),
    );
    final entriesRepo = _FakeEntriesRepository(_entry());
    await tester.pumpWidget(
      _wrap(dayRepo: dayRepo, entriesRepo: entriesRepo),
    );
    await tester.pumpAndSettle();

    expect(find.text('没识别出行为'), findsOneWidget);
    expect(find.textContaining('原话：明天打算跑步'), findsOneWidget);
    // A pending-only day still shows the empty hint (spec §5.5).
    expect(find.text('今天还没有记录，说一句吧'), findsOneWidget);

    await tester.tap(find.byKey(const Key('reparse-p1')));
    await tester.pumpAndSettle();

    expect(entriesRepo.reparsed, ['p1']);
    expect(dayRepo.dayCalls, hasLength(2));
  });

  testWidgets('shows the empty day state', (tester) async {
    await tester.pumpWidget(
      _wrap(dayRepo: _FakeDayPeriodRepository(_view())),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('今天还没有记录'), findsOneWidget);
    // Short/empty days must still accept the pull-to-refresh gesture.
    final listView = tester.widget<ListView>(find.byType(ListView));
    expect(listView.physics, isA<AlwaysScrollableScrollPhysics>());
  });

  testWidgets('shows an error state and retries', (tester) async {
    final dayRepo = _FakeDayPeriodRepository(_view())..error = Exception('boom');
    await tester.pumpWidget(_wrap(dayRepo: dayRepo));
    await tester.pumpAndSettle();

    expect(find.textContaining('加载失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);

    dayRepo.error = null;
    dayRepo.view = _view(
      didCount: 1,
      totalDurationMinutes: 30,
      timeline: [_activity(title: '跑步', durationMinutes: 30)],
    );
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();

    expect(find.text('跑步'), findsOneWidget);
  });

  testWidgets('send creates an entry and refreshes the timeline', (tester) async {
    final dayRepo = _FakeDayPeriodRepository(_view());
    final entriesRepo = _FakeEntriesRepository(
      _entry(activities: [_entryActivity(title: '跑步')]),
    );
    await tester.pumpWidget(
      _wrap(dayRepo: dayRepo, entriesRepo: entriesRepo),
    );
    await tester.pumpAndSettle();

    // The server reports the new activity after the send.
    dayRepo.view = _view(
      didCount: 1,
      totalDurationMinutes: 30,
      timeline: [_activity(title: '跑步', durationMinutes: 30)],
    );

    await tester.enterText(find.byKey(const Key('composerField')), '刚跑步了');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();

    expect(entriesRepo.created, ['刚跑步了']);
    expect(find.text('跑步'), findsOneWidget);
    expect(find.textContaining('1 次'), findsOneWidget);
  });

  testWidgets('shows a backfill snackbar when activities belong to another day',
      (tester) async {
    final dayRepo = _FakeDayPeriodRepository(_view());
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    final entriesRepo = _FakeEntriesRepository(
      _entry(
        activities: [
          _entryActivity(
            occurredAt: DateTime(
              yesterday.year,
              yesterday.month,
              yesterday.day,
              14,
              5,
            ),
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      _wrap(dayRepo: dayRepo, entriesRepo: entriesRepo),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('composerField')), '昨天下午跑了步');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();

    expect(find.textContaining('已记到'), findsOneWidget);
    expect(find.text('查看'), findsOneWidget);
  });

  testWidgets('the backfill 查看 link opens the day tab for the target date',
      (tester) async {
    final target = DateTime.now().subtract(const Duration(days: 1));
    final targetDate = DateTime(target.year, target.month, target.day);
    final dayRepo = _FakeDayPeriodRepository(
      _view(
        didCount: 1,
        timeline: [_activity(title: '旧记录')],
      ),
    );
    final entriesRepo = _FakeEntriesRepository(
      _entry(
        activities: [
          _entryActivity(
            occurredAt: DateTime(
              target.year,
              target.month,
              target.day,
              14,
              5,
            ),
          ),
        ],
      ),
    );
    final router = buildAppRouter(signedIn: true);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dayPeriodRepositoryProvider.overrideWithValue(dayRepo),
          entriesRepositoryProvider.overrideWithValue(entriesRepo),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('composerField')), '昨天下午跑了步');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('查看'));
    await tester.pumpAndSettle();

    // `/stats?tab=day&date=<target>` lands on the day tab for that date.
    const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    expect(
      find.text('${targetDate.month}/${targetDate.day} '
          '${weekdays[targetDate.weekday - 1]}'),
      findsOneWidget,
    );
    expect(dayRepo.dayCalls.last, targetDate);
    // The stats day tab rendered the shared day timeline.
    expect(find.text('旧记录'), findsOneWidget);
  });

  testWidgets('shows the parse-failure snackbar after a failed save',
      (tester) async {
    final dayRepo = _FakeDayPeriodRepository(_view());
    final entriesRepo = _FakeEntriesRepository(_entry(status: 'failed'));
    await tester.pumpWidget(
      _wrap(dayRepo: dayRepo, entriesRepo: entriesRepo),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('composerField')), '随便说说');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();

    expect(find.text('已保存，解析失败，可在时间线重试'), findsOneWidget);
  });

  testWidgets('shows an error snackbar when reparse fails', (tester) async {
    final dayRepo = _FakeDayPeriodRepository(
      _view(
        pendingEntries: [
          PendingEntry(
            id: 'p1',
            rawText: '明天打算跑步',
            inputAt: DateTime(2026, 11, 18, 13, 10),
            status: 'parsed',
          ),
        ],
      ),
    );
    final entriesRepo = _FakeEntriesRepository(
      _entry(),
      reparseError: Exception('boom'),
    );
    await tester.pumpWidget(
      _wrap(dayRepo: dayRepo, entriesRepo: entriesRepo),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('reparse-p1')));
    await tester.pumpAndSettle();

    expect(entriesRepo.reparsed, ['p1']);
    expect(find.text('重新解析失败，请重试'), findsOneWidget);
  });

  testWidgets('omits the zero 忍住 and missing mood segments', (tester) async {
    final dayRepo = _FakeDayPeriodRepository(
      _view(
        didCount: 2,
        totalDurationMinutes: 30,
        timeline: [_activity(title: '跑步', durationMinutes: 30)],
      ),
    );
    await tester.pumpWidget(_wrap(dayRepo: dayRepo));
    await tester.pumpAndSettle();

    expect(find.textContaining('2 次'), findsOneWidget);
    expect(find.textContaining('次忍住'), findsNothing);
    expect(find.textContaining('情绪'), findsNothing);
  });

  testWidgets('shows the raw quote once for an entry with two activities',
      (tester) async {
    const raw = '上午跑步又做了拉伸';
    final dayRepo = _FakeDayPeriodRepository(
      _view(
        didCount: 2,
        totalDurationMinutes: 50,
        timeline: [
          _activity(
            id: 'a1',
            entryId: 'e1',
            title: '跑步',
            durationMinutes: 30,
            occurredAt: DateTime(2026, 11, 18, 9),
            inputAt: DateTime(2026, 11, 18, 9, 5),
            rawText: raw,
          ),
          _activity(
            id: 'a2',
            entryId: 'e1',
            title: '拉伸',
            durationMinutes: 20,
            occurredAt: DateTime(2026, 11, 18, 11),
            inputAt: DateTime(2026, 11, 18, 9, 5),
            rawText: raw,
          ),
        ],
      ),
    );
    await tester.pumpWidget(_wrap(dayRepo: dayRepo));
    await tester.pumpAndSettle();

    expect(find.text('原话：$raw'), findsOneWidget);
  });

  testWidgets('labels a failed pending entry as 未解析', (tester) async {
    final dayRepo = _FakeDayPeriodRepository(
      _view(
        pendingEntries: [
          PendingEntry(
            id: 'p1',
            rawText: '这句话没听懂',
            inputAt: DateTime(2026, 11, 18, 13, 10),
            status: 'failed',
          ),
        ],
      ),
    );
    await tester.pumpWidget(_wrap(dayRepo: dayRepo));
    await tester.pumpAndSettle();

    expect(find.text('未解析'), findsOneWidget);
    expect(find.text('没识别出行为'), findsNothing);
    expect(find.textContaining('这句话没听懂'), findsOneWidget);
  });

  testWidgets('shows the loading skeleton until the day view arrives',
      (tester) async {
    final dayRepo = _CompleterDayPeriodRepository();
    await tester.pumpWidget(_wrap(dayRepo: dayRepo));
    await tester.pump();

    expect(find.byKey(const Key('daySkeleton')), findsOneWidget);
    expect(find.text('今天还没有记录，说一句吧'), findsNothing);

    dayRepo.completer.complete(
      _view(
        didCount: 1,
        totalDurationMinutes: 10,
        timeline: [_activity(title: '跑步')],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('daySkeleton')), findsNothing);
    expect(find.text('跑步'), findsOneWidget);
  });

  testWidgets('truncates outcomes to two and shows +N', (tester) async {
    final dayRepo = _FakeDayPeriodRepository(
      _view(
        didCount: 1,
        totalDurationMinutes: 30,
        timeline: [
          _activity(
            title: '跑步',
            outcomes: const ['感觉不错', '很轻松', '还想再来'],
          ),
        ],
      ),
    );
    await tester.pumpWidget(_wrap(dayRepo: dayRepo));
    await tester.pumpAndSettle();

    expect(find.text('运动 · 感觉不错 · 很轻松 · +1'), findsOneWidget);
    expect(find.textContaining('还想再来'), findsNothing);
  });

  testWidgets('labels hour and day precision rows', (tester) async {
    final dayRepo = _FakeDayPeriodRepository(
      _view(
        didCount: 2,
        totalDurationMinutes: 60,
        timeline: [
          _activity(
            id: 'a1',
            entryId: 'e1',
            title: '开会',
            timePrecision: 'hour',
            timeOfDay: 'exact',
            occurredAt: DateTime(2026, 11, 18, 9),
            inputAt: DateTime(2026, 11, 18, 9, 5),
          ),
          _activity(
            id: 'a2',
            entryId: 'e2',
            title: '在家休息',
            timePrecision: 'day',
            timeOfDay: 'unknown',
            occurredAt: DateTime(2026, 11, 18, 12),
            inputAt: DateTime(2026, 11, 18, 8, 5),
            rawText: '今天在家休息',
          ),
        ],
      ),
    );
    await tester.pumpWidget(_wrap(dayRepo: dayRepo));
    await tester.pumpAndSettle();

    expect(find.text('9 点左右'), findsOneWidget);
    expect(find.text('当天'), findsOneWidget);
    expect(find.textContaining('记录于 08:05'), findsOneWidget);
    expect(find.text('未注明'), findsOneWidget);
  });

  testWidgets('rolls to the new day when refreshed after midnight',
      (tester) async {
    var now = DateTime(2026, 11, 18, 23, 55);
    final dayRepo = _FakeDayPeriodRepository(
      _view(
        didCount: 1,
        totalDurationMinutes: 20,
        timeline: [_activity(title: '旧的一天')],
      ),
    );
    await tester.pumpWidget(_wrap(dayRepo: dayRepo, now: () => now));
    await tester.pumpAndSettle();

    expect(find.text('11/18'), findsOneWidget);
    expect(dayRepo.dayCalls, [DateTime(2026, 11, 18)]);

    now = DateTime(2026, 11, 19, 0, 5);
    dayRepo.view = _view(
      didCount: 1,
      totalDurationMinutes: 30,
      timeline: [_activity(title: '新的一天')],
    );
    await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();

    expect(dayRepo.dayCalls, [DateTime(2026, 11, 18), DateTime(2026, 11, 19)]);
    expect(find.text('11/19'), findsOneWidget);
    expect(find.text('新的一天'), findsOneWidget);
    expect(find.text('旧的一天'), findsNothing);
  });

  testWidgets('a send after midnight moves the page to the new day',
      (tester) async {
    var now = DateTime(2026, 11, 18, 23, 55);
    final dayRepo = _FakeDayPeriodRepository(_view());
    final entriesRepo = _FakeEntriesRepository(
      _entry(
        activities: [
          _entryActivity(occurredAt: DateTime(2026, 11, 18, 22, 30)),
        ],
      ),
    );
    await tester.pumpWidget(
      _wrap(dayRepo: dayRepo, entriesRepo: entriesRepo, now: () => now),
    );
    await tester.pumpAndSettle();

    now = DateTime(2026, 11, 19, 0, 5);
    dayRepo.view = _view(
      didCount: 1,
      totalDurationMinutes: 30,
      timeline: [_activity(title: '新的一天')],
    );
    await tester.enterText(find.byKey(const Key('composerField')), '刚跑步了');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();

    // Exactly one request per day: the rolled key must not be fetched twice.
    expect(dayRepo.dayCalls, [DateTime(2026, 11, 18), DateTime(2026, 11, 19)]);
    expect(find.text('11/19'), findsOneWidget);
    expect(find.text('新的一天'), findsOneWidget);
    // The backfill baseline is the new day, so 11/18 counts as "another day".
    expect(find.textContaining('已记到 11/18'), findsOneWidget);
  });

  testWidgets('fetches the new day only after an entry created past midnight',
      (tester) async {
    var now = DateTime(2026, 11, 18, 23, 55);
    final dayRepo = _FakeDayPeriodRepository(_view());
    final entriesRepo = _CompleterEntriesRepository(
      _entry(
        activities: [
          _entryActivity(occurredAt: DateTime(2026, 11, 19, 0, 1)),
        ],
      ),
    );
    await tester.pumpWidget(
      _wrap(dayRepo: dayRepo, entriesRepo: entriesRepo, now: () => now),
    );
    await tester.pumpAndSettle();

    expect(dayRepo.dayCalls, [DateTime(2026, 11, 18)]);

    now = DateTime(2026, 11, 19, 0, 5);
    // The day view the fake serves once the new day is requested includes the
    // activity created across midnight.
    dayRepo.view = _view(
      didCount: 1,
      totalDurationMinutes: 10,
      timeline: [_activity(title: '新的一天')],
    );
    await tester.enterText(find.byKey(const Key('composerField')), '跨午夜记录');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pump();

    // The POST is still pending: the new day must not be fetched yet, so it
    // cannot cache a timeline that misses this entry.
    expect(entriesRepo.created, ['跨午夜记录']);
    expect(dayRepo.dayCalls, [DateTime(2026, 11, 18)]);
    expect(find.text('11/18'), findsOneWidget);

    entriesRepo.completer.complete(entriesRepo.entry);
    await tester.pumpAndSettle();

    // The new day is fetched exactly once, and only after the entry exists.
    expect(dayRepo.dayCalls, [DateTime(2026, 11, 18), DateTime(2026, 11, 19)]);
    expect(find.text('11/19'), findsOneWidget);
    expect(find.text('新的一天'), findsOneWidget);
  });

  testWidgets('surfaces a refresh failure after sending', (tester) async {
    final dayRepo = _FakeDayPeriodRepository(
      _view(
        didCount: 1,
        totalDurationMinutes: 20,
        timeline: [
          _activity(
            id: 'old',
            entryId: 'old',
            title: '旧记录',
            durationMinutes: 20,
            occurredAt: DateTime(2026, 11, 18, 8),
          ),
        ],
      ),
    );
    final entriesRepo = _FakeEntriesRepository(
      _entry(activities: [_entryActivity()]),
    );
    await tester.pumpWidget(
      _wrap(dayRepo: dayRepo, entriesRepo: entriesRepo),
    );
    await tester.pumpAndSettle();

    dayRepo.error = Exception('refresh down');
    await tester.enterText(find.byKey(const Key('composerField')), '刚跑步了');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();

    expect(find.text('刷新失败，显示上次数据'), findsOneWidget);
    // The already-loaded day view stays on screen.
    expect(find.text('旧记录'), findsOneWidget);
  });

  testWidgets('surfaces a pull-to-refresh failure', (tester) async {
    final dayRepo = _FakeDayPeriodRepository(
      _view(
        didCount: 1,
        totalDurationMinutes: 20,
        timeline: [
          _activity(
            id: 'old',
            entryId: 'old',
            title: '旧记录',
            durationMinutes: 20,
            occurredAt: DateTime(2026, 11, 18, 8),
          ),
        ],
      ),
    );
    await tester.pumpWidget(_wrap(dayRepo: dayRepo));
    await tester.pumpAndSettle();

    dayRepo.error = Exception('refresh down');
    await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();

    expect(find.text('刷新失败，显示上次数据'), findsOneWidget);
    expect(find.text('旧记录'), findsOneWidget);
  });

  testWidgets('does not report a successful reparse as failed when refresh fails',
      (tester) async {
    final dayRepo = _FakeDayPeriodRepository(
      _view(
        pendingEntries: [
          PendingEntry(
            id: 'p1',
            rawText: '明天打算跑步',
            inputAt: DateTime(2026, 11, 18, 13, 10),
            status: 'parsed',
          ),
        ],
      ),
    );
    final entriesRepo = _FakeEntriesRepository(_entry());
    await tester.pumpWidget(
      _wrap(dayRepo: dayRepo, entriesRepo: entriesRepo),
    );
    await tester.pumpAndSettle();

    dayRepo.error = Exception('refresh down');
    await tester.tap(find.byKey(const Key('reparse-p1')));
    await tester.pumpAndSettle();

    expect(entriesRepo.reparsed, ['p1']);
    expect(find.text('刷新失败，显示上次数据'), findsOneWidget);
    expect(find.text('重新解析失败，请重试'), findsNothing);
  });

  testWidgets('reveals the new activity period after sending', (tester) async {
    final baseTimeline = <TimelineActivity>[
      _activity(
        id: 'm1',
        entryId: 'old-m',
        title: '早饭',
        occurredAt: DateTime(2026, 11, 18, 8),
        inputAt: DateTime(2026, 11, 18, 8),
        durationMinutes: 20,
      ),
      for (var index = 0; index < 7; index++)
        _activity(
          id: 'p$index',
          entryId: 'old-p$index',
          title: '工作$index',
          category: '工作',
          occurredAt: DateTime(2026, 11, 18, 13, index * 5),
          inputAt: DateTime(2026, 11, 18, 13, index * 5),
          durationMinutes: 60,
        ),
      for (var index = 0; index < 7; index++)
        _activity(
          id: 'e$index',
          entryId: 'old-e$index',
          title: '休息$index',
          occurredAt: DateTime(2026, 11, 18, 19, index * 5),
          inputAt: DateTime(2026, 11, 18, 19, index * 5),
          durationMinutes: 30,
        ),
    ];
    final dayRepo = _FakeDayPeriodRepository(
      _view(
        didCount: 15,
        totalDurationMinutes: 500,
        timeline: baseTimeline,
      ),
    );
    final entriesRepo = _FakeEntriesRepository(
      _entry(activities: [_entryActivity()]),
    );
    await tester.pumpWidget(
      _wrap(dayRepo: dayRepo, entriesRepo: entriesRepo),
    );
    await tester.pumpAndSettle();

    final scrollable = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    final bottomOffset = scrollable.position.pixels;
    expect(bottomOffset, greaterThan(0));

    dayRepo.view = _view(
      didCount: 16,
      totalDurationMinutes: 515,
      timeline: [
        ...baseTimeline,
        _activity(
          id: 'new',
          entryId: 'e-created',
          title: '晨跑',
          occurredAt: DateTime(2026, 11, 18, 7),
          inputAt: DateTime(2026, 11, 18, 8),
          durationMinutes: 15,
        ),
      ],
    );

    await tester.enterText(find.byKey(const Key('composerField')), '早上跑了步');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();

    expect(scrollable.position.pixels, lessThan(bottomOffset));
    expect(find.text('晨跑'), findsOneWidget);
    final morning = tester.getRect(find.text('上午'));
    expect(morning.top, greaterThanOrEqualTo(0));
    expect(morning.top, lessThan(400));
  });
}

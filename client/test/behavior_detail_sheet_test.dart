import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/day_period_models.dart';
import 'package:record_myself/features/stats/behavior_detail_sheet.dart';

const _zero = TimeOfDayCount(didCount: 0, didNotCount: 0, durationMinutes: 0);

TimeOfDayBreakdown _breakdown({
  int morning = 0,
  int afternoon = 0,
  int evening = 0,
  int night = 0,
}) {
  return TimeOfDayBreakdown(
    morning: TimeOfDayCount(
      didCount: morning,
      didNotCount: 0,
      durationMinutes: 0,
    ),
    afternoon: TimeOfDayCount(
      didCount: afternoon,
      didNotCount: 0,
      durationMinutes: 0,
    ),
    evening: TimeOfDayCount(
      didCount: evening,
      didNotCount: 0,
      durationMinutes: 0,
    ),
    night: TimeOfDayCount(
      didCount: night,
      didNotCount: 0,
      durationMinutes: 0,
    ),
    unknown: _zero,
  );
}

BehaviorStat _behavior({
  String key = '刷短视频',
  String category = '休息娱乐',
  int didCount = 4,
  int didNotCount = 0,
  int durationMinutes = 360,
  int previousDidCount = 1,
  int previousDidNotCount = 0,
  int trendLength = 8,
  bool yearlyTrend = false,
  TimeOfDayBreakdown? byTimeOfDay,
  DateTime? lastOccurredAt,
}) {
  return BehaviorStat(
    behaviorKey: key,
    category: category,
    didCount: didCount,
    didNotCount: didNotCount,
    durationMinutes: durationMinutes,
    previousDidCount: previousDidCount,
    previousDidNotCount: previousDidNotCount,
    previousDurationMinutes: 0,
    byTimeOfDay: byTimeOfDay ??
        const TimeOfDayBreakdown(
          morning: _zero,
          afternoon: _zero,
          evening: _zero,
          night: _zero,
          unknown: _zero,
        ),
    lastOccurredAt: lastOccurredAt,
    trend: [
      for (var index = 0; index < trendLength; index++)
        TrendPoint(
          periodStart: yearlyTrend
              ? DateTime(2022 + index, 1, 1)
              : DateTime(2026, 9, 28 + index * 7),
          didCount: didCount,
          didNotCount: didNotCount,
          durationMinutes: durationMinutes,
        ),
    ],
  );
}

Future<void> _open(WidgetTester tester, BehaviorStat behavior) async {
  tester.view.physicalSize = const Size(390, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showBehaviorDetailSheet(context, behavior),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Color _barColor(WidgetTester tester, String slot) {
  final container = tester.widget<Container>(
    find.byKey(Key('timeSlotBar-$slot')),
  );
  return (container.decoration! as BoxDecoration).color!;
}

void main() {
  testWidgets('shows the title, category, total and 8-period trend',
      (tester) async {
    await _open(tester, _behavior());

    expect(find.byKey(const Key('behaviorDetail')), findsOneWidget);
    expect(find.text('刷短视频'), findsOneWidget);
    expect(find.text('休息娱乐'), findsOneWidget);
    expect(find.text('4 次 · 360 分钟'), findsOneWidget);

    final chart = tester.widget<BarChart>(
      find.byKey(const Key('behaviorDetailChart')),
    );
    expect(chart.data.barGroups, hasLength(8));
    final primary = Theme.of(
      tester.element(find.byKey(const Key('behaviorDetail'))),
    ).colorScheme.primary;
    expect(chart.data.barGroups.last.barRods.single.color, primary);
    expect(chart.data.barGroups.first.barRods.single.color, isNot(primary));
    expect(find.text('9/28 – 11/16'), findsOneWidget);
    expect(find.text('近 8 期 · 做了次数'), findsOneWidget);
  });

  testWidgets('uses a 5-bar trend with year labels for the year view',
      (tester) async {
    await _open(tester, _behavior(trendLength: 5, yearlyTrend: true));

    final chart = tester.widget<BarChart>(
      find.byKey(const Key('behaviorDetailChart')),
    );
    expect(chart.data.barGroups, hasLength(5));
    final primary = Theme.of(
      tester.element(find.byKey(const Key('behaviorDetail'))),
    ).colorScheme.primary;
    expect(chart.data.barGroups.last.barRods.single.color, primary);
    expect(find.text('2022 – 2026'), findsOneWidget);
    expect(find.text('近 5 期 · 做了次数'), findsOneWidget);
  });

  testWidgets('uses the hold series for a did_not-only behavior',
      (tester) async {
    await _open(
      tester,
      _behavior(didCount: 0, didNotCount: 3, durationMinutes: 0),
    );

    final chart = tester.widget<BarChart>(
      find.byKey(const Key('behaviorDetailChart')),
    );
    expect(chart.data.barGroups, hasLength(8));
    expect(chart.data.barGroups.last.barRods.single.toY, 3.0);
    final primary = Theme.of(
      tester.element(find.byKey(const Key('behaviorDetail'))),
    ).colorScheme.primary;
    expect(chart.data.barGroups.last.barRods.single.color, primary);
    expect(find.text('近 8 期 · 克制次数'), findsOneWidget);
  });

  testWidgets('renders four time-of-day bars and highlights the max',
      (tester) async {
    await _open(
      tester,
      _behavior(
        byTimeOfDay: _breakdown(
          afternoon: 1,
          evening: 3,
          night: 1,
        ),
      ),
    );

    expect(find.byKey(const Key('timeOfDayBars')), findsOneWidget);
    for (final slot in ['morning', 'afternoon', 'evening', 'night']) {
      expect(find.byKey(Key('timeSlotBar-$slot')), findsOneWidget);
    }
    expect(find.text('上午'), findsOneWidget);
    expect(find.text('下午'), findsOneWidget);
    expect(find.text('晚上'), findsOneWidget);
    expect(find.text('夜里'), findsOneWidget);

    final primary = Theme.of(
      tester.element(find.byKey(const Key('behaviorDetail'))),
    ).colorScheme.primary;
    expect(_barColor(tester, 'evening'), primary);
    expect(_barColor(tester, 'morning'), isNot(primary));
    expect(_barColor(tester, 'afternoon'), isNot(primary));
  });

  testWidgets('hides the time-of-day block when every slot is zero',
      (tester) async {
    await _open(tester, _behavior());

    expect(find.byKey(const Key('timeOfDayBars')), findsNothing);
    expect(find.text('时段分布'), findsNothing);
  });

  testWidgets('highlights only the first tied time-of-day maximum',
      (tester) async {
    await _open(
      tester,
      _behavior(byTimeOfDay: _breakdown(afternoon: 2, evening: 2)),
    );

    final primary = Theme.of(
      tester.element(find.byKey(const Key('behaviorDetail'))),
    ).colorScheme.primary;
    expect(_barColor(tester, 'afternoon'), primary);
    expect(_barColor(tester, 'evening'), isNot(primary));
  });

  testWidgets('shows the unknown count when only the unknown slot is set',
      (tester) async {
    await _open(
      tester,
      _behavior(
        byTimeOfDay: const TimeOfDayBreakdown(
          morning: _zero,
          afternoon: _zero,
          evening: _zero,
          night: _zero,
          unknown: TimeOfDayCount(
            didCount: 2,
            didNotCount: 1,
            durationMinutes: 0,
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('timeOfDayBars')), findsNothing);
    expect(find.byKey(const Key('timeOfDayUnknown')), findsOneWidget);
    expect(find.text('未注明 3 次'), findsOneWidget);
  });

  testWidgets('did_not-only behavior shows hold split and hold delta',
      (tester) async {
    await _open(
      tester,
      _behavior(
        key: '玩手机',
        didCount: 0,
        didNotCount: 4,
        durationMinutes: 0,
        previousDidCount: 0,
        previousDidNotCount: 3,
      ),
    );

    expect(find.text('忍住 4 次'), findsOneWidget);
    expect(find.text('做了 0 次 · 忍住 4 次'), findsOneWidget);
    expect(find.text('↑ 比上期多 1 次'), findsOneWidget);
    expect(find.text('→ 与上期持平'), findsNothing);
  });

  testWidgets('mixed behavior compares did, matching the behavior row',
      (tester) async {
    await _open(
      tester,
      _behavior(
        key: '玩手机',
        didCount: 2,
        didNotCount: 3,
        durationMinutes: 60,
        previousDidCount: 5,
        previousDidNotCount: 1,
      ),
    );

    expect(find.text('做了 2 次 · 忍住 3 次'), findsOneWidget);
    expect(find.text('↓ 比上期少 3 次'), findsOneWidget);
    expect(find.text('↑ 比上期多 2 次'), findsNothing);
  });

  testWidgets('shows a negative did delta', (tester) async {
    await _open(
      tester,
      _behavior(
        didCount: 2,
        durationMinutes: 30,
        previousDidCount: 5,
      ),
    );

    expect(find.text('↓ 比上期少 3 次'), findsOneWidget);
    expect(find.text('↑ 比上期多 3 次'), findsNothing);
  });

  testWidgets('did-only behavior omits the hold split and uses did delta',
      (tester) async {
    await _open(tester, _behavior());

    expect(find.text('做了 4 次'), findsOneWidget);
    expect(find.textContaining('忍住'), findsNothing);
    expect(find.text('↑ 比上期多 3 次'), findsOneWidget);
  });

  testWidgets('shows the last occurrence and omits it when null',
      (tester) async {
    await _open(
      tester,
      _behavior(lastOccurredAt: DateTime(2026, 11, 18, 21, 30)),
    );
    expect(find.text('上次 11/18 21:30'), findsOneWidget);

    await tester.tap(find.byKey(const Key('behaviorDetailClose')));
    await tester.pumpAndSettle();

    await _open(tester, _behavior());
    expect(find.textContaining('上次'), findsNothing);
  });

  testWidgets('close button dismisses the sheet', (tester) async {
    await _open(tester, _behavior());
    expect(find.byKey(const Key('behaviorDetail')), findsOneWidget);

    await tester.tap(find.byKey(const Key('behaviorDetailClose')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('behaviorDetail')), findsNothing);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/day_period_models.dart';
import 'package:record_myself/features/stats/problem_card.dart';

TimeOfDayCount _slot(int minutes) =>
    TimeOfDayCount(didCount: 1, didNotCount: 0, durationMinutes: minutes);

TimeOfDayBreakdown _breakdown({int morning = 0}) => TimeOfDayBreakdown(
      morning: _slot(morning),
      afternoon: const TimeOfDayCount(didCount: 0, didNotCount: 0, durationMinutes: 0),
      evening: const TimeOfDayCount(didCount: 0, didNotCount: 0, durationMinutes: 0),
      night: const TimeOfDayCount(didCount: 0, didNotCount: 0, durationMinutes: 0),
      unknown: const TimeOfDayCount(didCount: 0, didNotCount: 0, durationMinutes: 0),
    );

void main() {
  testWidgets('renders the problem headline and plan summary', (tester) async {
    final stats = PeriodStats(
      type: 'week',
      anchor: DateTime(2026, 11, 22),
      start: DateTime(2026, 11, 16),
      end: DateTime(2026, 11, 22),
      previousStart: DateTime(2026, 11, 9),
      previousEnd: DateTime(2026, 11, 15),
      summary: const PeriodSummary(
        didCount: 23,
        didNotCount: 0,
        totalDurationMinutes: 512,
        selfControlCount: 0,
        missedCount: 0,
      ),
      previous: const PeriodSummary(
        didCount: 0,
        didNotCount: 0,
        totalDurationMinutes: 0,
        selfControlCount: 0,
        missedCount: 0,
      ),
      behaviors: [
        BehaviorStat(
          behaviorKey: '刷视频',
          category: '休息娱乐',
          didCount: 11,
          didNotCount: 0,
          durationMinutes: 322,
          previousDidCount: 0,
          previousDidNotCount: 0,
          previousDurationMinutes: 0,
          byTimeOfDay: _breakdown(morning: 322),
          trend: const [],
        ),
      ],
      categories: const [
        CategoryStat(category: '休息娱乐', count: 13, durationMinutes: 342),
        CategoryStat(category: '学习', count: 4, durationMinutes: 85),
        CategoryStat(category: '运动', count: 3, durationMinutes: 55),
      ],
      missingDurationCount: 5,
      planSummary: const PlanSummary(
        planned: 2,
        done: 1,
        missed: 1,
        completionRate: 0.5,
        topBlocker: '刷视频',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: ProblemCard(stats: stats))),
    );

    expect(find.textContaining('早上刷视频 322 分钟'), findsOneWidget);
    expect(find.textContaining('娱乐 342 分钟'), findsOneWidget);
    expect(find.textContaining('计划 2 件'), findsOneWidget);
    expect(find.textContaining('刷视频'), findsWidgets);
  });
}

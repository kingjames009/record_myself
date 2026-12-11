import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/day_period_models.dart';
import 'package:record_myself/features/stats/category_time_chart.dart';

void main() {
  testWidgets('renders category legend, total and missing note', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CategoryTimeChart(
            categories: [
              CategoryStat(category: '休息娱乐', count: 6, durationMinutes: 147),
              CategoryStat(category: '学习', count: 1, durationMinutes: 60),
            ],
            missingDurationCount: 2,
          ),
        ),
      ),
    );

    expect(find.text('207'), findsOneWidget);
    expect(find.text('休息娱乐 147 分钟 · 71%'), findsOneWidget);
    expect(find.text('学习 60 分钟 · 29%'), findsOneWidget);
    expect(find.textContaining('另有 2 条未记录时长'), findsOneWidget);
  });

  testWidgets('shows empty hint when no duration', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CategoryTimeChart(categories: [], missingDurationCount: 3),
        ),
      ),
    );

    expect(find.text('还没有可统计的时长'), findsOneWidget);
  });

  testWidgets('renders window total and unrecorded slice', (tester) async {
    const window = WindowStats(
      enabled: true,
      start: '06:00',
      end: '22:00',
      totalMinutes: 960,
      recordedMinutes: 90,
      unrecordedMinutes: 870,
      overlapping: false,
      unknownTimeCount: 1,
      outsideCount: 1,
      categories: [
        WindowCategoryStat(category: '学习', count: 1, durationMinutes: 60),
        WindowCategoryStat(category: '休息娱乐', count: 1, durationMinutes: 30),
      ],
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CategoryTimeChart(
            categories: [],
            missingDurationCount: 2,
            window: window,
          ),
        ),
      ),
    );

    expect(find.text('06:00–22:00 · 共 960 分钟'), findsOneWidget);
    expect(find.text('960'), findsOneWidget);
    expect(find.text('休息娱乐 30 分钟 · 3% · 占已记录 33%'), findsOneWidget);
    expect(find.text('未记录 870 分钟 · 91%'), findsOneWidget);
    expect(find.textContaining('1 条时段不明'), findsOneWidget);
    expect(find.textContaining('1 条窗口外'), findsOneWidget);
  });
}

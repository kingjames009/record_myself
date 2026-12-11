import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/api_client.dart';
import 'package:record_myself/data/summary_models.dart';
import 'package:record_myself/data/summary_repository.dart';
import 'package:record_myself/features/stats/review_sheet.dart';
import 'package:record_myself/state/providers.dart';

class _FakeSummaryRepository implements SummaryRepository {
  _FakeSummaryRepository({this.summary, this.error});

  Summary? summary;
  Object? error;
  Completer<Summary>? pending;
  Completer<Summary>? nextPending;

  final calls = <({String type, DateTime start, bool force})>[];

  @override
  Future<Summary> generate(
    String periodType,
    DateTime periodStart, {
    bool force = false,
  }) {
    calls.add((type: periodType, start: periodStart, force: force));
    final next = nextPending;
    if (next != null) {
      nextPending = null;
      return next.future;
    }
    final pending = this.pending;
    if (pending != null) return pending.future;
    final error = this.error;
    if (error != null) return Future<Summary>.error(error);
    return Future<Summary>.value(summary!);
  }
}

Summary _summary({
  String periodType = 'week',
  DateTime? periodStart,
  String content = '旧总结纯文本',
  List<SummarySection>? sections,
  bool stale = false,
  DateTime? generatedAt,
}) {
  return Summary(
    periodType: periodType,
    periodStart: periodStart ?? DateTime(2026, 11, 16),
    content: content,
    model: 'deepseek-chat',
    generatedAt: generatedAt ?? DateTime(2026, 11, 18, 10, 30),
    stale: stale,
    sections: sections ?? const [],
  );
}

const _fiveSections = <SummarySection>[
  SummarySection(title: '上期对照', body: '上期观察：21 点后刷短视频 ≤ 3 次。'),
  SummarySection(title: '本期事实', body: '本周记录 10 次活动、740 分钟。'),
  SummarySection(title: '正负模式', body: '正面：跑步 2 次；负面：下班后刷视频。'),
  SummarySection(title: '建议', body: '1 把手机放到客厅充电；2 设 20 分钟计时器。'),
  SummarySection(title: '下期观察', body: '21 点后刷短视频 ≤ 3 次。'),
];

Future<void> _pump(
  WidgetTester tester,
  _FakeSummaryRepository repo, {
  String periodType = 'week',
  DateTime? periodStart,
}) async {
  tester.view.physicalSize = const Size(390, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [summaryRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        home: Scaffold(
          body: ReviewSheet(
            periodType: periodType,
            periodStart: periodStart ?? DateTime(2026, 11, 16),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('renders the five sections, meta and highlighted focus block',
      (tester) async {
    final repo = _FakeSummaryRepository(
      summary: _summary(sections: _fiveSections),
    );
    await _pump(tester, repo);

    for (final title in [
      '【上期对照】',
      '【本期事实】',
      '【正负模式】',
      '【建议】',
      '【下期观察】',
    ]) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.textContaining('本周记录 10 次活动'), findsOneWidget);
    expect(find.text('生成于 11/18 10:30'), findsOneWidget);

    expect(find.byKey(const Key('reviewFocus')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('reviewFocus')),
        matching: find.text('21 点后刷短视频 ≤ 3 次。'),
      ),
      findsOneWidget,
    );

    expect(
      repo.calls.single,
      (type: 'week', start: DateTime(2026, 11, 16), force: false),
    );
  });

  testWidgets('empty sections render the content as plain text',
      (tester) async {
    final repo = _FakeSummaryRepository(
      summary: _summary(content: '【上期对照】旧总结没有分节。'),
    );
    await _pump(tester, repo);

    expect(find.text('【上期对照】旧总结没有分节。'), findsOneWidget);
    expect(find.byKey(const Key('reviewPlainContent')), findsOneWidget);
    expect(find.byKey(const Key('reviewFocus')), findsNothing);
    expect(find.text('【上期对照】'), findsNothing);
  });

  testWidgets('requests the day period with the selected start date',
      (tester) async {
    final repo = _FakeSummaryRepository(
      summary: _summary(
        periodType: 'day',
        periodStart: DateTime(2026, 11, 18),
      ),
    );
    await _pump(
      tester,
      repo,
      periodType: 'day',
      periodStart: DateTime(2026, 11, 18),
    );

    expect(find.text('11/18 复盘'), findsOneWidget);
    expect(
      repo.calls.single,
      (type: 'day', start: DateTime(2026, 11, 18), force: false),
    );
  });

  testWidgets('uses 本周复盘 and 本月复盘 titles', (tester) async {
    final weekRepo = _FakeSummaryRepository(summary: _summary());
    await _pump(tester, weekRepo);
    expect(find.text('本周复盘'), findsOneWidget);

    final monthRepo = _FakeSummaryRepository(
      summary: _summary(periodType: 'month', periodStart: DateTime(2026, 11)),
    );
    await _pump(
      tester,
      monthRepo,
      periodType: 'month',
      periodStart: DateTime(2026, 11),
    );
    expect(find.text('本月复盘'), findsOneWidget);
  });

  testWidgets('重新生成 requests force=true for the same period',
      (tester) async {
    final repo = _FakeSummaryRepository(
      summary: _summary(sections: _fiveSections),
    );
    await _pump(tester, repo);
    expect(repo.calls, hasLength(1));
    expect(repo.calls.single.force, isFalse);

    await tester.tap(find.byKey(const Key('reviewRegenerate')));
    await tester.pumpAndSettle();

    expect(repo.calls, hasLength(2));
    expect(repo.calls.last.type, 'week');
    expect(repo.calls.last.start, DateTime(2026, 11, 16));
    expect(repo.calls.last.force, isTrue);
  });

  testWidgets('regenerate shows loading and hides the button while pending',
      (tester) async {
    final repo = _FakeSummaryRepository(
      summary: _summary(sections: _fiveSections),
    );
    await _pump(tester, repo);

    final forced = Completer<Summary>();
    repo.nextPending = forced;
    await tester.tap(find.byKey(const Key('reviewRegenerate')));
    await tester.pump();

    expect(find.byKey(const Key('reviewLoading')), findsOneWidget);
    expect(find.text('正在复盘…'), findsOneWidget);
    expect(find.byKey(const Key('reviewRegenerate')), findsNothing);
    expect(repo.calls, hasLength(2));
    expect(repo.calls.last.force, isTrue);

    forced.complete(
      _summary(
        content: '新的复盘',
        sections: const [
          SummarySection(title: '本期事实', body: '新的复盘内容'),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('正在复盘…'), findsNothing);
    expect(find.text('新的复盘内容'), findsOneWidget);
    expect(repo.calls, hasLength(2));
  });

  testWidgets('shows the 422 insufficient-data copy', (tester) async {
    final repo = _FakeSummaryRepository(
      error: const ApiException(
        code: 'INSUFFICIENT_DATA',
        message: 'not enough activity',
        statusCode: 422,
      ),
    );
    await _pump(tester, repo);

    expect(find.text('本期活动少于 2 条，先多记几条'), findsOneWidget);
    expect(find.byKey(const Key('reviewRegenerate')), findsNothing);
  });

  testWidgets('shows the 502 summary-failed copy', (tester) async {
    final repo = _FakeSummaryRepository(
      error: const ApiException(
        code: 'SUMMARY_FAILED',
        message: 'llm failed',
        statusCode: 502,
      ),
    );
    await _pump(tester, repo);

    expect(find.text('生成失败，稍后重试'), findsOneWidget);
  });

  testWidgets('retry shows loading and hides the retry button while pending',
      (tester) async {
    final repo = _FakeSummaryRepository(
      error: const ApiException(
        code: 'SUMMARY_FAILED',
        message: 'llm failed',
        statusCode: 502,
      ),
    );
    await _pump(tester, repo);
    expect(find.text('生成失败，稍后重试'), findsOneWidget);

    final retry = Completer<Summary>();
    repo.error = null;
    repo.nextPending = retry;
    await tester.tap(find.byKey(const Key('reviewRetry')));
    await tester.pump();

    expect(find.byKey(const Key('reviewLoading')), findsOneWidget);
    expect(find.byKey(const Key('reviewRetry')), findsNothing);
    expect(repo.calls, hasLength(2));
    expect(repo.calls.last.force, isFalse);

    retry.complete(_summary(sections: _fiveSections));
    await tester.pumpAndSettle();

    expect(find.text('正在复盘…'), findsNothing);
    expect(find.text('【上期对照】'), findsOneWidget);
  });

  testWidgets('falls back to the generic error copy', (tester) async {
    final repo = _FakeSummaryRepository(error: Exception('boom'));
    await _pump(tester, repo);

    expect(find.text('加载失败，请重试'), findsOneWidget);
  });

  testWidgets('shows the stale banner', (tester) async {
    final repo = _FakeSummaryRepository(
      summary: _summary(sections: _fiveSections, stale: true),
    );
    await _pump(tester, repo);

    expect(find.byKey(const Key('reviewStale')), findsOneWidget);
    expect(find.text('活动有更新，建议重新生成'), findsOneWidget);
  });

  testWidgets('shows the loading copy while the request is in flight',
      (tester) async {
    final repo = _FakeSummaryRepository();
    repo.pending = Completer<Summary>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [summaryRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          home: Scaffold(
            body: ReviewSheet(
              periodType: 'week',
              periodStart: DateTime(2026, 11, 16),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('正在复盘…'), findsOneWidget);

    repo.pending!.complete(_summary(sections: _fiveSections));
    await tester.pumpAndSettle();

    expect(find.text('正在复盘…'), findsNothing);
    expect(find.text('【上期对照】'), findsOneWidget);
  });
}

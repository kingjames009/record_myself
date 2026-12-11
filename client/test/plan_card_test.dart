import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/day_period_models.dart';
import 'package:record_myself/data/plan_repository.dart';
import 'package:record_myself/features/today/plan_card.dart';
import 'package:record_myself/state/providers.dart';

class _FakePlanRepository implements PlanRepository {
  String? savedTitle;
  String? checkedStatus;
  String? checkedBlocker;

  @override
  Future<DailyPlan?> plan(DateTime date) async => null;

  @override
  Future<DailyPlan> savePlan(
    DateTime date, {
    required String title,
    int? expectedMinutes,
  }) async {
    savedTitle = title;
    return DailyPlan(
      id: 'p1',
      planDate: date,
      title: title,
      status: 'pending',
      expectedMinutes: expectedMinutes,
    );
  }

  @override
  Future<DailyPlan> checkPlan(
    DateTime date, {
    required String status,
    String? blocker,
  }) async {
    checkedStatus = status;
    checkedBlocker = blocker;
    return DailyPlan(
      id: 'p1',
      planDate: date,
      title: '写代码',
      status: status,
      blocker: blocker,
    );
  }
}

void main() {
  testWidgets('creates the daily plan', (tester) async {
    final fake = _FakePlanRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [planRepositoryProvider.overrideWithValue(fake)],
        child: MaterialApp(
          home: Scaffold(
            body: PlanCard(date: DateTime(2026, 11, 22), plan: null),
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField).first, '写完产品分析');
    await tester.tap(find.byKey(const Key('planSaveButton')));
    await tester.pumpAndSettle();

    expect(fake.savedTitle, '写完产品分析');
  });

  testWidgets('checks the plan as done', (tester) async {
    final fake = _FakePlanRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [planRepositoryProvider.overrideWithValue(fake)],
        child: MaterialApp(
          home: Scaffold(
            body: PlanCard(
              date: DateTime(2026, 11, 22),
              plan: DailyPlan(
                id: 'p1',
                planDate: DateTime(2026, 11, 22),
                title: '写代码',
                status: 'pending',
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('planDoneButton')));
    await tester.pumpAndSettle();

    expect(fake.checkedStatus, 'done');
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/activities_repository.dart';
import 'package:record_myself/data/models.dart';
import 'package:record_myself/features/today/quick_fill_sheet.dart';
import 'package:record_myself/state/providers.dart';

class _FakeActivitiesRepository implements ActivitiesRepository {
  int? duration;
  int? mood;

  @override
  Future<void> updateActivity(
    String activityId, {
    required int version,
    int? durationMinutes,
    int? moodScore,
    String? moodLabel,
    String? valence,
  }) async {
    duration = durationMinutes;
    mood = moodScore;
  }
}

void main() {
  testWidgets('quick fills duration and mood', (tester) async {
    final fake = _FakeActivitiesRepository();
    final activity = Activity(
      id: 'a1',
      occurredAt: DateTime(2026, 11, 22, 9),
      timeOfDay: 'morning',
      title: '刷视频',
      behaviorKind: 'did',
      category: '休息娱乐',
      tags: const [],
      components: const [],
      outcomes: const [],
      intensity: 'unknown',
      source: 'ai',
      version: 1,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [activitiesRepositoryProvider.overrideWithValue(fake)],
        child: MaterialApp(
          home: Scaffold(body: QuickFillSheet(activities: [activity])),
        ),
      ),
    );

    await tester.tap(find.text('30'));
    await tester.tap(find.text('好'));
    await tester.tap(find.byKey(const Key('quickFillSave')));
    await tester.pumpAndSettle();

    expect(fake.duration, 30);
    expect(fake.mood, 2);
  });
}

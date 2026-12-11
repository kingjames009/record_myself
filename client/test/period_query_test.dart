import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/day_period_models.dart';
import 'package:record_myself/data/day_period_repository.dart';
import 'package:record_myself/state/providers.dart';

const _summary = PeriodSummary(
  didCount: 1,
  didNotCount: 0,
  totalDurationMinutes: 30,
  selfControlCount: 0,
  missedCount: 0,
);

PeriodStats _periodStats(String type, DateTime anchor) {
  return PeriodStats(
    type: type,
    anchor: anchor,
    start: anchor,
    end: anchor,
    previousStart: anchor,
    previousEnd: anchor,
    summary: _summary,
    previous: _summary,
    behaviors: const [],
  );
}

class _FakeDayPeriodRepository implements DayPeriodRepository {
  final periodCalls = <({String type, DateTime anchor})>[];

  @override
  Future<DayView> day(DateTime date) async {
    throw UnimplementedError();
  }

  @override
  Future<PeriodStats> period(String type, DateTime anchor) async {
    periodCalls.add((type: type, anchor: anchor));
    return _periodStats(type, anchor);
  }
}

void main() {
  group('periodQueryProvider', () {
    test('defaults to this week anchored today', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final query = container.read(periodQueryProvider);
      final now = DateTime.now();

      expect(query.type, 'week');
      expect(query.anchor, DateTime(now.year, now.month, now.day));
    });

    test('reset keeps the period type and returns to today', () {
      final query = PeriodQuery(type: 'month', anchor: DateTime(2025, 1, 15));
      final reset = query.reset();
      final now = DateTime.now();

      expect(reset.type, 'month');
      expect(reset.anchor, DateTime(now.year, now.month, now.day));
    });
  });

  group('periodStatsProvider', () {
    test('requests the selected period from the repository', () async {
      final fake = _FakeDayPeriodRepository();
      final container = ProviderContainer(
        overrides: [dayPeriodRepositoryProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);

      final anchor = DateTime(2026, 11, 18);
      container.read(periodQueryProvider.notifier).state =
          PeriodQuery(type: 'month', anchor: anchor);
      final sub = container.listen(periodStatsProvider, (_, _) {});
      addTearDown(sub.close);

      final stats = await container.read(periodStatsProvider.future);

      expect(fake.periodCalls.single.type, 'month');
      expect(fake.periodCalls.single.anchor, anchor);
      expect(stats.type, 'month');
      expect(stats.anchor, anchor);
    });

    test('rejects day queries because the day uses dayViewProvider', () async {
      final fake = _FakeDayPeriodRepository();
      final container = ProviderContainer(
        overrides: [dayPeriodRepositoryProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);

      container.read(periodQueryProvider.notifier).state =
          PeriodQuery(type: 'day', anchor: DateTime(2026, 11, 18));
      final sub = container.listen(periodStatsProvider, (_, _) {});
      addTearDown(sub.close);

      await expectLater(
        container.read(periodStatsProvider.future),
        throwsA(isA<UnsupportedError>()),
      );
      expect(fake.periodCalls, isEmpty);
    });
  });

  group('PeriodQuery.shift', () {
    test('moves a day by one day', () {
      final query = PeriodQuery(type: 'day', anchor: DateTime(2026, 11, 18));
      expect(query.shift(1).anchor, DateTime(2026, 11, 19));
      expect(query.shift(-1).anchor, DateTime(2026, 11, 17));
      expect(query.shift(1).type, 'day');
    });

    test('moves a week by seven days', () {
      final query = PeriodQuery(type: 'week', anchor: DateTime(2026, 11, 18));
      expect(query.shift(1).anchor, DateTime(2026, 11, 25));
      expect(query.shift(-1).anchor, DateTime(2026, 11, 11));
    });

    test('moves a month across a year boundary', () {
      final query = PeriodQuery(type: 'month', anchor: DateTime(2026, 1, 15));
      expect(query.shift(-1).anchor, DateTime(2025, 12, 15));
      expect(query.shift(1).anchor, DateTime(2026, 2, 15));
    });

    test('clamps a month-end anchor to the target month length', () {
      final query = PeriodQuery(type: 'month', anchor: DateTime(2026, 1, 31));
      expect(query.shift(1).anchor, DateTime(2026, 2, 28));
    });

    test('moves a year by one year', () {
      final query = PeriodQuery(type: 'year', anchor: DateTime(2026, 11, 18));
      expect(query.shift(-1).anchor, DateTime(2025, 11, 18));
      expect(query.shift(1).anchor, DateTime(2027, 11, 18));
    });
  });
}

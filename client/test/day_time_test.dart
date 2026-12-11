import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/day_period_models.dart';
import 'package:record_myself/features/day/day_time.dart';

TimelineActivity _activity({
  required DateTime occurredAt,
  String timePrecision = 'minute',
  String timeOfDay = 'exact',
  int? durationMinutes,
}) {
  return TimelineActivity(
    id: 'a1',
    entryId: 'e1',
    occurredAt: occurredAt,
    timePrecision: timePrecision,
    timeOfDay: timeOfDay,
    title: '壶铃',
    behaviorKind: 'did',
    category: '运动',
    outcomes: const [],
    rawText: '做了十分钟的壶铃锻炼',
    inputAt: DateTime(2026, 11, 16, 10, 24),
    durationMinutes: durationMinutes,
  );
}

void main() {
  group('timeLabel', () {
    test('minute + exact shows local HH:mm', () {
      final activity = _activity(
        occurredAt: DateTime(2026, 11, 16, 10, 24),
        timePrecision: 'minute',
        timeOfDay: 'exact',
      );
      expect(timeLabel(activity), '10:24');
    });

    test('hour + exact shows around the hour', () {
      final activity = _activity(
        occurredAt: DateTime(2026, 11, 16, 10, 24),
        timePrecision: 'hour',
        timeOfDay: 'exact',
      );
      expect(timeLabel(activity), '10 点左右');
    });

    test('period + morning shows 上午', () {
      final activity = _activity(
        occurredAt: DateTime(2026, 11, 16, 8),
        timePrecision: 'period',
        timeOfDay: 'morning',
      );
      expect(timeLabel(activity), '上午');
    });

    test('period + unknown shows 未注明', () {
      final activity = _activity(
        occurredAt: DateTime(2026, 11, 16, 8),
        timePrecision: 'period',
        timeOfDay: 'unknown',
      );
      expect(timeLabel(activity), '未注明');
    });

    test('day precision shows 当天', () {
      final activity = _activity(
        occurredAt: DateTime(2026, 11, 16, 12),
        timePrecision: 'day',
        timeOfDay: 'unknown',
      );
      expect(timeLabel(activity), '当天');
    });
  });

  group('groupOf', () {
    test('explicit morning wins', () {
      final activity = _activity(
        occurredAt: DateTime(2026, 11, 16, 22, 30),
        timePrecision: 'period',
        timeOfDay: 'morning',
      );
      expect(groupOf(activity), 'morning');
    });

    test('explicit evening wins', () {
      final activity = _activity(
        occurredAt: DateTime(2026, 11, 16, 10, 24),
        timePrecision: 'period',
        timeOfDay: 'evening',
      );
      expect(groupOf(activity), 'evening');
    });

    test('exact 22:30 groups to evening', () {
      final activity = _activity(
        occurredAt: DateTime(2026, 11, 16, 22, 30),
        timePrecision: 'minute',
        timeOfDay: 'exact',
      );
      expect(groupOf(activity), 'evening');
    });

    test('exact 04:59 groups to night', () {
      final activity = _activity(
        occurredAt: DateTime(2026, 11, 16, 4, 59),
        timePrecision: 'minute',
        timeOfDay: 'exact',
      );
      expect(groupOf(activity), 'night');
    });

    test('exact 05:00 groups to morning', () {
      final activity = _activity(
        occurredAt: DateTime(2026, 11, 16, 5),
        timePrecision: 'minute',
        timeOfDay: 'exact',
      );
      expect(groupOf(activity), 'morning');
    });

    test('unknown time of day groups to unknown', () {
      final activity = _activity(
        occurredAt: DateTime(2026, 11, 16, 10, 24),
        timePrecision: 'minute',
        timeOfDay: 'unknown',
      );
      expect(groupOf(activity), 'unknown');
    });

    test('day precision with unknown groups to unknown', () {
      final activity = _activity(
        occurredAt: DateTime(2026, 11, 16, 12),
        timePrecision: 'day',
        timeOfDay: 'unknown',
      );
      expect(groupOf(activity), 'unknown');
    });
  });

  group('durationLabel', () {
    test('formats minutes', () {
      expect(durationLabel(30), '30 分钟');
    });

    test('formats hours and minutes', () {
      expect(durationLabel(75), '1 小时 15 分钟');
    });

    test('formats whole hours', () {
      expect(durationLabel(120), '2 小时');
    });

    test('null is empty', () {
      expect(durationLabel(null), '');
    });
  });
}

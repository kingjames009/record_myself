import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/day_period_models.dart';

Map<String, dynamic> _zeroTimeOfDay() => {
      'did_count': 0,
      'did_not_count': 0,
      'duration_minutes': 0,
    };

void main() {
  test('parses period stats with behavior details', () {
    final stats = PeriodStats.fromJson({
      'type': 'week',
      'anchor': '2026-11-18',
      'start': '2026-11-16',
      'end': '2026-11-22',
      'previous_start': '2026-11-09',
      'previous_end': '2026-11-15',
      'summary': {
        'did_count': 10, 'did_not_count': 2, 'total_duration_minutes': 740,
        'self_control_count': 2, 'missed_count': 1,
        'self_control_rate': 0.6667, 'mood_average': 0.3,
      },
      'previous': {
        'did_count': 8, 'did_not_count': 1, 'total_duration_minutes': 600,
        'self_control_count': 1, 'missed_count': 0,
        'self_control_rate': 1.0, 'mood_average': 0.1,
      },
      'behaviors': [
        {
          'behavior_key': '刷短视频', 'category': '休息娱乐',
          'did_count': 4, 'did_not_count': 0, 'duration_minutes': 360,
          'previous_did_count': 3, 'previous_did_not_count': 0,
          'previous_duration_minutes': 240,
          'last_occurred_at': '2026-11-18T13:30:00Z',
          'by_time_of_day': {
            'morning': {'did_count': 0, 'did_not_count': 0, 'duration_minutes': 0},
            'afternoon': {'did_count': 0, 'did_not_count': 0, 'duration_minutes': 0},
            'evening': {'did_count': 3, 'did_not_count': 0, 'duration_minutes': 300},
            'night': {'did_count': 1, 'did_not_count': 0, 'duration_minutes': 60},
            'unknown': {'did_count': 0, 'did_not_count': 0, 'duration_minutes': 0},
          },
          'trend': [
            {'period_start': '2026-11-16', 'did_count': 4, 'did_not_count': 0, 'duration_minutes': 360}
          ],
        }
      ],
    });
    expect(stats.type, 'week');
    expect(stats.start, DateTime(2026, 11, 16));
    expect(stats.summary.didCount, 10);
    expect(stats.behaviors.single.durationMinutes, 360);
    expect(stats.behaviors.single.byTimeOfDay.evening.didCount, 3);
    expect(stats.behaviors.single.trend.single.didCount, 4);
  });

  test('parses previous counts and did-not-only behavior edge cases', () {
    final stats = PeriodStats.fromJson({
      'type': 'week',
      'anchor': '2026-11-18',
      'start': '2026-11-16',
      'end': '2026-11-22',
      'previous_start': '2026-11-09',
      'previous_end': '2026-11-15',
      'summary': {
        'did_count': 0, 'did_not_count': 3, 'total_duration_minutes': 0,
        'self_control_count': 3, 'missed_count': 0,
        'self_control_rate': 1.0, 'mood_average': null,
      },
      'previous': {
        'did_count': 8, 'did_not_count': 1, 'total_duration_minutes': 600,
        'self_control_count': 1, 'missed_count': 0,
        'self_control_rate': 1.0, 'mood_average': 0.1,
      },
      'behaviors': [
        {
          'behavior_key': '早睡', 'category': '作息',
          'did_count': 0, 'did_not_count': 3, 'duration_minutes': 0,
          'previous_did_count': 1, 'previous_did_not_count': 2,
          'previous_duration_minutes': 45,
          'last_occurred_at': null,
          'by_time_of_day': {
            'morning': _zeroTimeOfDay(),
            'afternoon': _zeroTimeOfDay(),
            'evening': _zeroTimeOfDay(),
            'night': _zeroTimeOfDay(),
            'unknown': {
              'did_count': 0,
              'did_not_count': 3,
              'duration_minutes': 0,
            },
          },
          'trend': <dynamic>[],
        }
      ],
    });
    expect(stats.previous.didCount, 8);
    expect(stats.previous.didNotCount, 1);
    expect(stats.previous.totalDurationMinutes, 600);
    final behavior = stats.behaviors.single;
    expect(behavior.previousDidCount, 1);
    expect(behavior.previousDidNotCount, 2);
    expect(behavior.previousDurationMinutes, 45);
    expect(behavior.lastOccurredAt, isNull);
    expect(behavior.totalCount, 3);
    expect(behavior.trend, isEmpty);
  });
}

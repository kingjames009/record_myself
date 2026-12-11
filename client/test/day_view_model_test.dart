import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/day_period_models.dart';

void main() {
  test('parses day view timeline and pending', () {
    final view = DayView.fromJson({
      'date': '2026-11-18',
      'did_count': 2,
      'did_not_count': 1,
      'total_duration_minutes': 150,
      'self_control_count': 1,
      'missed_count': 0,
      'self_control_rate': 1.0,
      'mood_average': 0.0,
      'timeline': [
        {
          'id': 'a1',
          'entry_id': 'e1',
          'occurred_at': '2026-11-18T02:24:00Z',
          'time_precision': 'minute',
          'time_of_day': 'exact',
          'title': '壶铃',
          'category': '运动',
          'behavior_kind': 'did',
          'duration_minutes': 10,
          'outcomes': ['感觉不错'],
          'valence': null,
          'mood_score': 1,
          'raw_text': '做了十分钟的壶铃锻炼',
          'input_at': '2026-11-18T02:24:30Z',
        }
      ],
      'pending_entries': [
        {
          'id': 'e2',
          'raw_text': '明天打算跑步',
          'input_at': '2026-11-18T13:10:00Z',
          'status': 'parsed',
        }
      ],
    });
    expect(view.date, DateTime(2026, 11, 18));
    expect(view.timeline.single.title, '壶铃');
    expect(view.timeline.single.timePrecision, 'minute');
    expect(view.timeline.single.outcomes, ['感觉不错']);
    expect(view.pendingEntries.single.status, 'parsed');
  });

  test('handles empty timeline, missing pending entries and null metrics', () {
    final view = DayView.fromJson({
      'date': '2026-11-18',
      'did_count': 0,
      'did_not_count': 0,
      'total_duration_minutes': 0,
      'self_control_count': 0,
      'missed_count': 0,
      'self_control_rate': null,
      'mood_average': null,
      'timeline': <dynamic>[],
    });
    expect(view.timeline, isEmpty);
    expect(view.pendingEntries, isEmpty);
    expect(view.selfControlRate, isNull);
    expect(view.moodAverage, isNull);
  });
}

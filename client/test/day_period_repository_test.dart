import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/api_client.dart';
import 'package:record_myself/data/day_period_repository.dart';
import 'package:record_myself/data/token_store.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);
  final ResponseBody Function(RequestOptions options) handler;
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async => handler(options);
  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Map<String, dynamic> body) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
    );

Map<String, dynamic> _dayPayload() => {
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
    };

Map<String, dynamic> _emptyTimeOfDay() => {
      'did_count': 0,
      'did_not_count': 0,
      'duration_minutes': 0,
    };

Map<String, dynamic> _periodPayload() => {
      'type': 'week',
      'anchor': '2026-11-18',
      'start': '2026-11-16',
      'end': '2026-11-22',
      'previous_start': '2026-11-09',
      'previous_end': '2026-11-15',
      'summary': {
        'did_count': 10,
        'did_not_count': 2,
        'total_duration_minutes': 740,
        'self_control_count': 2,
        'missed_count': 1,
        'self_control_rate': 0.6667,
        'mood_average': 0.3,
      },
      'previous': {
        'did_count': 8,
        'did_not_count': 1,
        'total_duration_minutes': 600,
        'self_control_count': 1,
        'missed_count': 0,
        'self_control_rate': 1.0,
        'mood_average': 0.1,
      },
      'behaviors': [
        {
          'behavior_key': '刷短视频',
          'category': '休息娱乐',
          'did_count': 4,
          'did_not_count': 0,
          'duration_minutes': 360,
          'previous_did_count': 3,
          'previous_did_not_count': 0,
          'previous_duration_minutes': 240,
          'last_occurred_at': '2026-11-18T13:30:00Z',
          'by_time_of_day': {
            'morning': _emptyTimeOfDay(),
            'afternoon': _emptyTimeOfDay(),
            'evening': {
              'did_count': 3,
              'did_not_count': 0,
              'duration_minutes': 300,
            },
            'night': {
              'did_count': 1,
              'did_not_count': 0,
              'duration_minutes': 60,
            },
            'unknown': _emptyTimeOfDay(),
          },
          'trend': [
            {
              'period_start': '2026-11-16',
              'did_count': 4,
              'did_not_count': 0,
              'duration_minutes': 360,
            }
          ],
        }
      ],
    };

void main() {
  test('parses day view', () async {
    final client = ApiClient(baseUrl: 'http://test', store: InMemoryTokenStore());
    client.dio.httpClientAdapter = _FakeAdapter((options) {
      expect(options.path, '/api/v1/stats/day');
      expect(options.queryParameters['date'], '2026-11-18');
      return _json(200, _dayPayload());
    });
    final repo = HttpDayPeriodRepository(client);

    final view = await repo.day(DateTime(2026, 11, 18));
    expect(view.date, DateTime(2026, 11, 18));
    expect(view.timeline.single.title, '壶铃');
    expect(view.timeline.single.timePrecision, 'minute');
    expect(view.pendingEntries.single.rawText, '明天打算跑步');
  });

  test('sends period type and anchor', () async {
    final client = ApiClient(baseUrl: 'http://test', store: InMemoryTokenStore());
    client.dio.httpClientAdapter = _FakeAdapter((options) {
      expect(options.path, '/api/v1/stats/period');
      expect(options.queryParameters['type'], 'week');
      expect(options.queryParameters['anchor'], '2026-11-18');
      return _json(200, _periodPayload());
    });
    final repo = HttpDayPeriodRepository(client);

    final stats = await repo.period('week', DateTime(2026, 11, 18));
    expect(stats.type, 'week');
    expect(stats.behaviors.single.behaviorKey, '刷短视频');
    expect(stats.behaviors.single.byTimeOfDay.evening.didCount, 3);
  });
}

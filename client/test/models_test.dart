import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/models.dart';

void main() {
  test('parses auth response', () {
    final json = {
      'user': {'id': 'u1', 'email': 'a@example.com', 'timezone': 'Asia/Shanghai'},
      'access_token': 'access',
      'refresh_token': 'refresh',
      'token_type': 'bearer',
    };
    final auth = AuthSession.fromJson(json);
    expect(auth.user.email, 'a@example.com');
    expect(auth.tokens.accessToken, 'access');
    expect(auth.tokens.refreshToken, 'refresh');
  });

  test('parses entry with empty activities', () {
    final entry = Entry.fromJson({
      'id': 'e1',
      'raw_text': '刚锻炼了30分钟',
      'input_at': '2026-11-16T04:30:00+00:00',
      'status': 'parsed',
      'activities': <dynamic>[],
    });
    expect(entry.rawText, '刚锻炼了30分钟');
    expect(entry.activities, isEmpty);
    expect(entry.status, 'parsed');
  });

  test('parses activity fields', () {
    final activity = Activity.fromJson({
      'id': 'a1',
      'occurred_at': '2026-11-16T11:40:00+08:00',
      'time_precision': 'minute',
      'time_of_day': 'exact',
      'title': '散步 30 分钟',
      'behavior_kind': 'did',
      'behavior_key': '散步',
      'category': '运动',
      'tags': ['锻炼'],
      'detail': '以散步为主',
      'duration_minutes': 30,
      'is_trivial': false,
      'components': [
        {'label': '散步', 'role': 'main'},
      ],
      'outcomes': ['神清气爽'],
      'intensity': 'low',
      'mood_score': 2,
      'mood_label': '神清气爽',
      'valence': 'positive',
      'source': 'ai',
      'version': 1,
    });
    expect(activity.title, '散步 30 分钟');
    expect(activity.durationMinutes, 30);
    expect(activity.components, hasLength(1));
    expect(activity.outcomes, ['神清气爽']);
  });
}

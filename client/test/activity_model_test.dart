import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/models.dart';

Map<String, dynamic> _json({Map<String, dynamic> overrides = const {}}) => {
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
        {'label': '散步', 'role': 'main'}
      ],
      'outcomes': ['神清气爽'],
      'intensity': 'low',
      'mood_score': 2,
      'mood_label': '神清气爽',
      'valence': 'positive',
      'source': 'ai',
      'version': 1,
      ...overrides,
    };

void main() {
  test('parses optional fields with defaults', () {
    final activity = Activity.fromJson(_json());
    expect(activity.behaviorKey, '散步');
    expect(activity.timePrecision, 'minute');
    expect(activity.isTrivial, isFalse);
    expect(activity.components.single.label, '散步');
  });

  test('tolerates missing optional fields', () {
    final activity = Activity.fromJson({
      'id': 'a2',
      'occurred_at': '2026-11-16T11:40:00+08:00',
      'time_of_day': 'exact',
      'title': '没玩手机',
      'behavior_kind': 'did_not',
      'category': '休息娱乐',
      'tags': <dynamic>[],
      'outcomes': <dynamic>[],
      'intensity': 'unknown',
      'source': 'ai',
      'version': 1,
    });
    expect(activity.components, isEmpty);
    expect(activity.durationMinutes, isNull);
    expect(activity.behaviorKey, isNull);
  });
}

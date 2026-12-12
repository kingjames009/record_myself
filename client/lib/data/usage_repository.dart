import 'api_client.dart';
import 'usage_models.dart';

abstract class UsageRepository {
  Future<UsageDay> day(DateTime date);
  Future<UsageRange> range(DateTime start, DateTime end);
  Future<void> sync({
    required DateTime date,
    required String tz,
    required int unlockCount,
    required int? screenOnMinutes,
    required int? firstUnlockAtMillis,
    required List<Map<String, dynamic>> apps,
  });
}

class HttpUsageRepository implements UsageRepository {
  HttpUsageRepository(this._api);

  final ApiClient _api;

  String _day(DateTime value) => value.toIso8601String().substring(0, 10);

  @override
  Future<UsageDay> day(DateTime date) async {
    final json = await _api.get(
      '/api/v1/usage/day',
      query: {'date': _day(date)},
    );
    return UsageDay.fromJson(json);
  }

  @override
  Future<UsageRange> range(DateTime start, DateTime end) async {
    final json = await _api.get(
      '/api/v1/usage/range',
      query: {'start': _day(start), 'end': _day(end)},
    );
    return UsageRange.fromJson(json);
  }

  @override
  Future<void> sync({
    required DateTime date,
    required String tz,
    required int unlockCount,
    required int? screenOnMinutes,
    required int? firstUnlockAtMillis,
    required List<Map<String, dynamic>> apps,
  }) async {
    await _api.post(
      '/api/v1/usage/sync',
      data: {
        'date': _day(date),
        'tz': tz,
        'unlock_count': unlockCount,
        'screen_on_minutes': screenOnMinutes,
        'first_unlock_at': firstUnlockAtMillis == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(firstUnlockAtMillis)
                .toIso8601String(),
        'apps': apps,
      },
    );
  }
}

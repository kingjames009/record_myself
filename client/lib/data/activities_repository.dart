import 'api_client.dart';

abstract class ActivitiesRepository {
  Future<void> updateActivity(
    String activityId, {
    required int version,
    int? durationMinutes,
    int? moodScore,
    String? moodLabel,
    String? valence,
  });
}

class HttpActivitiesRepository implements ActivitiesRepository {
  HttpActivitiesRepository(this._api);

  final ApiClient _api;

  @override
  Future<void> updateActivity(
    String activityId, {
    required int version,
    int? durationMinutes,
    int? moodScore,
    String? moodLabel,
    String? valence,
  }) async {
    final data = <String, dynamic>{};
    if (durationMinutes != null) data['duration_minutes'] = durationMinutes;
    if (moodScore != null) {
      data['mood_score'] = moodScore;
      data['mood_label'] = moodLabel;
      data['valence'] = valence;
    }
    if (data.isEmpty) return;
    await _api.patch(
      '/api/v1/activities/$activityId',
      data: data,
      headers: {'If-Match': '$version'},
    );
  }
}

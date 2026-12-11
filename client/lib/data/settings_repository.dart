import 'api_client.dart';
import 'models.dart';

abstract class SettingsRepository {
  Future<User> me();
  Future<User> updateDayWindow({String? start, String? end});
}

class HttpSettingsRepository implements SettingsRepository {
  HttpSettingsRepository(this._api);

  final ApiClient _api;

  @override
  Future<User> me() async {
    final json = await _api.get('/api/v1/me');
    return User.fromJson(json);
  }

  @override
  Future<User> updateDayWindow({String? start, String? end}) async {
    await _api.patch(
      '/api/v1/me',
      data: {'day_window_start': start, 'day_window_end': end},
    );
    return me();
  }
}

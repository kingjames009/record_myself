import 'api_client.dart';
import 'habit_models.dart';

abstract class HabitRepository {
  Future<HabitOverview> overview(DateTime date);
  Future<void> logHabit(
    String habitId, {
    required String status,
    int? minutes,
  });
  Future<void> logUrge({
    required String trigger,
    required String action,
    required bool resisted,
  });
  Future<void> checkEnvironment(String itemId, {required bool done});
  Future<void> configureEnvironment(String itemId, {required bool configured});
  Future<HabitItem> createHabit({
    required String name,
    required String kind,
    required String scene,
    String? cue,
    String? twoMinuteVersion,
    String? mantra,
    String? stackAfter,
    int sortOrder = 0,
  });
  Future<void> updateHabit(
    String habitId, {
    String? name,
    String? scene,
    String? cue,
    String? twoMinuteVersion,
    String? mantra,
    String? stackAfter,
    bool? active,
    int? sortOrder,
  });
  Future<void> archiveHabit(String habitId);
  Future<void> updateIdentity(String statement);
}

class HttpHabitRepository implements HabitRepository {
  HttpHabitRepository(this._api);

  final ApiClient _api;

  @override
  Future<HabitOverview> overview(DateTime date) async {
    final json = await _api.get(
      '/api/v1/habits/overview',
      query: {'date': date.toIso8601String().substring(0, 10)},
    );
    return HabitOverview.fromJson(json);
  }

  @override
  Future<void> logHabit(
    String habitId, {
    required String status,
    int? minutes,
  }) async {
    await _api.post(
      '/api/v1/habits/$habitId/log',
      data: {'status': status, 'minutes': minutes},
    );
  }

  @override
  Future<void> logUrge({
    required String trigger,
    required String action,
    required bool resisted,
  }) async {
    await _api.post(
      '/api/v1/habits/urges',
      data: {'trigger': trigger, 'action': action, 'resisted': resisted},
    );
  }

  @override
  Future<void> checkEnvironment(String itemId, {required bool done}) async {
    await _api.put(
      '/api/v1/habits/environment/$itemId',
      data: {'done': done},
    );
  }

  @override
  Future<void> configureEnvironment(
    String itemId, {
    required bool configured,
  }) async {
    await _api.put(
      '/api/v1/habits/environment/$itemId/configure',
      data: {'configured': configured},
    );
  }

  @override
  Future<HabitItem> createHabit({
    required String name,
    required String kind,
    required String scene,
    String? cue,
    String? twoMinuteVersion,
    String? mantra,
    String? stackAfter,
    int sortOrder = 0,
  }) async {
    final json = await _api.post(
      '/api/v1/habits',
      data: {
        'name': name,
        'kind': kind,
        'scene': scene,
        'cue': cue,
        'two_minute_version': twoMinuteVersion,
        'mantra': mantra,
        'stack_after': stackAfter,
        'sort_order': sortOrder,
      },
    );
    return HabitItem.fromJson(json);
  }

  @override
  Future<void> updateHabit(
    String habitId, {
    String? name,
    String? scene,
    String? cue,
    String? twoMinuteVersion,
    String? mantra,
    String? stackAfter,
    bool? active,
    int? sortOrder,
  }) async {
    final data = <String, dynamic>{};
    if (name != null) data['name'] = name;
    if (scene != null) data['scene'] = scene;
    if (cue != null) data['cue'] = cue;
    if (twoMinuteVersion != null) data['two_minute_version'] = twoMinuteVersion;
    if (mantra != null) data['mantra'] = mantra;
    if (stackAfter != null) data['stack_after'] = stackAfter;
    if (active != null) data['active'] = active;
    if (sortOrder != null) data['sort_order'] = sortOrder;
    await _api.patch('/api/v1/habits/$habitId', data: data);
  }

  @override
  Future<void> archiveHabit(String habitId) async {
    await _api.delete('/api/v1/habits/$habitId');
  }

  @override
  Future<void> updateIdentity(String statement) async {
    await _api.patch(
      '/api/v1/me',
      data: {'identity_statement': statement},
    );
  }
}

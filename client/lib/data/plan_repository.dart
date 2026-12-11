import 'package:intl/intl.dart';

import 'api_client.dart';
import 'day_period_models.dart';

abstract class PlanRepository {
  Future<DailyPlan?> plan(DateTime date);
  Future<DailyPlan> savePlan(
    DateTime date, {
    required String title,
    int? expectedMinutes,
  });
  Future<DailyPlan> checkPlan(
    DateTime date, {
    required String status,
    String? blocker,
  });
}

class HttpPlanRepository implements PlanRepository {
  HttpPlanRepository(this._api);

  final ApiClient _api;
  final _dayFormat = DateFormat('yyyy-MM-dd');

  @override
  Future<DailyPlan?> plan(DateTime date) async {
    try {
      final json = await _api.get('/api/v1/plans/${_dayFormat.format(date)}');
      return DailyPlan.fromJson(json);
    } on ApiException catch (error) {
      if (error.statusCode == 404) return null;
      rethrow;
    }
  }

  @override
  Future<DailyPlan> savePlan(
    DateTime date, {
    required String title,
    int? expectedMinutes,
  }) async {
    final json = await _api.put(
      '/api/v1/plans/${_dayFormat.format(date)}',
      data: {'title': title, 'expected_minutes': expectedMinutes},
    );
    return DailyPlan.fromJson(json);
  }

  @override
  Future<DailyPlan> checkPlan(
    DateTime date, {
    required String status,
    String? blocker,
  }) async {
    final json = await _api.post(
      '/api/v1/plans/${_dayFormat.format(date)}/check',
      data: {'status': status, 'blocker': blocker},
    );
    return DailyPlan.fromJson(json);
  }
}

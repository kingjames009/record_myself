import 'package:intl/intl.dart';

import 'api_client.dart';
import 'day_period_models.dart';

abstract class DayPeriodRepository {
  Future<DayView> day(DateTime date);
  Future<PeriodStats> period(String type, DateTime anchor);
}

class HttpDayPeriodRepository implements DayPeriodRepository {
  HttpDayPeriodRepository(this._api);

  final ApiClient _api;
  final _dayFormat = DateFormat('yyyy-MM-dd');

  @override
  Future<DayView> day(DateTime date) async {
    final json = await _api.get(
      '/api/v1/stats/day',
      query: {'date': _dayFormat.format(date)},
    );
    return DayView.fromJson(json);
  }

  @override
  Future<PeriodStats> period(String type, DateTime anchor) async {
    final json = await _api.get(
      '/api/v1/stats/period',
      query: {'type': type, 'anchor': _dayFormat.format(anchor)},
    );
    return PeriodStats.fromJson(json);
  }
}

import 'package:intl/intl.dart';

import 'api_client.dart';
import 'summary_models.dart';

abstract class SummaryRepository {
  Future<Summary> generate(String periodType, DateTime periodStart, {bool force = false});
}

class HttpSummaryRepository implements SummaryRepository {
  HttpSummaryRepository(this._api);

  final ApiClient _api;

  @override
  Future<Summary> generate(
    String periodType,
    DateTime periodStart, {
    bool force = false,
  }) =>
      _generate({
        'period_type': periodType,
        'period_start': DateFormat('yyyy-MM-dd').format(periodStart),
        'force': force,
      });

  Future<Summary> _generate(Map<String, dynamic> body) async {
    final json = await _api.post('/api/v1/summaries/generate', data: body);
    return Summary.fromJson(json);
  }
}

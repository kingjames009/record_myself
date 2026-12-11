import 'package:uuid/uuid.dart';

import 'api_client.dart';
import 'models.dart';

abstract class EntriesRepository {
  Future<Entry> create(String text, {String? requestId});
  Future<Entry> reparse(String entryId);
}

class HttpEntriesRepository implements EntriesRepository {
  HttpEntriesRepository(this._api);

  final ApiClient _api;
  final _uuid = const Uuid();

  @override
  Future<Entry> create(String text, {String? requestId}) async {
    try {
      final json = await _api.post(
        '/api/v1/entries',
        data: {'text': text, 'request_id': requestId ?? _uuid.v4()},
      );
      return Entry.fromJson(json);
    } catch (error) {
      throw toApiException(error);
    }
  }

  @override
  Future<Entry> reparse(String entryId) async {
    try {
      final json = await _api.post('/api/v1/entries/$entryId/reparse');
      return Entry.fromJson(json);
    } catch (error) {
      throw toApiException(error);
    }
  }
}

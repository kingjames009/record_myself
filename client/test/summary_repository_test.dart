import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/api_client.dart';
import 'package:record_myself/data/summary_repository.dart';
import 'package:record_myself/data/token_store.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);
  final ResponseBody Function(RequestOptions options) handler;
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async => handler(options);
  @override
  void close({bool force = false}) {}
}

void main() {
  test('generate posts period_type/period_start/force and parses sections', () async {
    final store = InMemoryTokenStore();
    final client = ApiClient(baseUrl: 'http://test', store: store);
    Map<String, dynamic>? body;
    String? path;
    client.dio.httpClientAdapter = _FakeAdapter((options) {
      body = options.data as Map<String, dynamic>;
      path = options.path;
      return ResponseBody.fromString(
        jsonEncode({
          'period_type': 'week',
          'period_start': '2026-11-16',
          'content': '【上期对照】无\n【本期事实】晚上刷短视频 4 次。',
          'sections': [
            {'title': '上期对照', 'body': '无'},
            {'title': '本期事实', 'body': '晚上刷短视频 4 次。'},
          ],
          'model': 'deepseek-chat',
          'generated_at': '2026-11-18T02:30:00+00:00',
          'stale': false,
        }),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    });
    final repo = HttpSummaryRepository(client);

    final summary = await repo.generate('week', DateTime(2026, 11, 16), force: true);
    expect(path, '/api/v1/summaries/generate');
    expect(body?['period_type'], 'week');
    expect(body?['period_start'], '2026-11-16');
    expect(body?['force'], isTrue);
    expect(summary.sections, hasLength(2));
    expect(summary.sections.first.title, '上期对照');
  });
}

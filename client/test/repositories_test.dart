import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/api_client.dart';
import 'package:record_myself/data/auth_repository.dart';
import 'package:record_myself/data/entries_repository.dart';
import 'package:record_myself/data/models.dart';
import 'package:record_myself/data/token_store.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);
  final ResponseBody Function(RequestOptions options) handler;
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async => handler(options);
  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Map<String, dynamic> body) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
    );

void main() {
  test('login saves tokens and returns user', () async {
    final store = InMemoryTokenStore();
    final client = ApiClient(baseUrl: 'http://test', store: store);
    client.dio.httpClientAdapter = _FakeAdapter((options) => _json(200, {
          'user': {'id': 'u1', 'email': 'a@example.com', 'timezone': 'Asia/Shanghai'},
          'access_token': 'a',
          'refresh_token': 'r',
        }));
    final repo = HttpAuthRepository(client, store);

    final user = await repo.login('a@example.com', 'secret123');
    expect(user.email, 'a@example.com');
    expect((await store.read())?.accessToken, 'a');
  });

  test('logout clears tokens even if api fails', () async {
    final store = InMemoryTokenStore();
    await store.save(const AuthTokens(accessToken: 'a', refreshToken: 'r'));
    final client = ApiClient(baseUrl: 'http://test', store: store);
    client.dio.httpClientAdapter = _FakeAdapter((options) => _json(500, {'code': 'INTERNAL'}));
    final repo = HttpAuthRepository(client, store);

    await repo.logout();
    expect(await store.read(), isNull);
  });

  test('create entry posts text and request_id', () async {
    final store = InMemoryTokenStore();
    final client = ApiClient(baseUrl: 'http://test', store: store);
    Map<String, dynamic>? body;
    client.dio.httpClientAdapter = _FakeAdapter((options) {
      body = options.data as Map<String, dynamic>;
      return _json(201, {
        'id': 'e1',
        'raw_text': '刚跑步了',
        'input_at': '2026-11-16T04:30:00+00:00',
        'status': 'parsed',
        'activities': <dynamic>[],
      });
    });
    final repo = HttpEntriesRepository(client);

    final entry = await repo.create('刚跑步了');
    expect(entry.rawText, '刚跑步了');
    expect(body?['request_id'], isNotEmpty);
  });

  test('reparse sends POST and parses entry', () async {
    final store = InMemoryTokenStore();
    final client = ApiClient(baseUrl: 'http://test', store: store);
    client.dio.httpClientAdapter = _FakeAdapter((options) {
      expect(options.method, 'POST');
      expect(options.path, '/api/v1/entries/e1/reparse');
      return _json(200, {
        'id': 'e1',
        'raw_text': '做了十分钟的壶铃锻炼',
        'input_at': '2026-11-18T02:24:30+00:00',
        'status': 'parsed',
        'activities': <dynamic>[],
      });
    });
    final repo = HttpEntriesRepository(client);

    final entry = await repo.reparse('e1');
    expect(entry.id, 'e1');
    expect(entry.status, 'parsed');
  });
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/api_client.dart';
import 'package:record_myself/data/models.dart';
import 'package:record_myself/data/token_store.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      handler(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Map<String, dynamic> body) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

void main() {
  test('attaches bearer token', () async {
    final store = InMemoryTokenStore();
    await store.save(const AuthTokens(accessToken: 'token-1', refreshToken: 'r1'));
    final client = ApiClient(baseUrl: 'http://test', store: store);
    String? seenAuth;
    client.dio.httpClientAdapter = _FakeAdapter((options) {
      seenAuth = options.headers['Authorization'] as String?;
      return _json(200, {'status': 'ok'});
    });

    await client.get('/api/v1/me');
    expect(seenAuth, 'Bearer token-1');
  });

  test('refreshes once on 401 and retries', () async {
    final store = InMemoryTokenStore();
    await store.save(const AuthTokens(accessToken: 'old', refreshToken: 'r1'));
    final client = ApiClient(baseUrl: 'http://test', store: store);
    var calls = 0;
    client.dio.httpClientAdapter = _FakeAdapter((options) {
      calls++;
      if (options.path.contains('/auth/refresh')) {
        return _json(200, {
          'user': {'id': 'u1', 'email': 'a@example.com', 'timezone': 'Asia/Shanghai'},
          'access_token': 'new',
          'refresh_token': 'r2',
        });
      }
      final auth = options.headers['Authorization'];
      if (auth == 'Bearer new') return _json(200, {'ok': true});
      return _json(401, {'code': 'UNAUTHORIZED', 'message': '未登录'});
    });

    final result = await client.get('/api/v1/me');
    expect(result['ok'], true);
    expect(calls, 3);
    expect((await store.read())?.accessToken, 'new');
  });

  test('maps error body to ApiException', () async {
    final store = InMemoryTokenStore();
    final client = ApiClient(baseUrl: 'http://test', store: store);
    client.dio.httpClientAdapter = _FakeAdapter(
      (options) => _json(409, {'code': 'EMAIL_TAKEN', 'message': '该邮箱已注册'}),
    );

    expect(
      () => client.post('/api/v1/auth/register', data: {}),
      throwsA(
        isA<ApiException>()
            .having((e) => e.code, 'code', 'EMAIL_TAKEN')
            .having((e) => e.statusCode, 'statusCode', 409),
      ),
    );
  });

  test('concurrent 401s trigger a single refresh', () async {
    final store = InMemoryTokenStore();
    await store.save(const AuthTokens(accessToken: 'old', refreshToken: 'r1'));
    final client = ApiClient(baseUrl: 'http://test', store: store);
    var refreshCalls = 0;
    client.dio.httpClientAdapter = _FakeAdapter((options) {
      if (options.path.contains('/auth/refresh')) {
        refreshCalls++;
        return _json(200, {
          'user': {'id': 'u1', 'email': 'a@example.com', 'timezone': 'Asia/Shanghai'},
          'access_token': 'new',
          'refresh_token': 'r2',
        });
      }
      if (options.headers['Authorization'] == 'Bearer new') {
        return _json(200, {'ok': true});
      }
      return _json(401, {'code': 'UNAUTHORIZED', 'message': '未登录'});
    });

    await Future.wait([client.get('/api/v1/a'), client.get('/api/v1/b')]);
    expect(refreshCalls, 1);
  });

  test('refresh rejection clears tokens', () async {
    final store = InMemoryTokenStore();
    await store.save(const AuthTokens(accessToken: 'old', refreshToken: 'r1'));
    final client = ApiClient(baseUrl: 'http://test', store: store);
    client.dio.httpClientAdapter = _FakeAdapter((options) {
      if (options.path.contains('/auth/refresh')) {
        return _json(401, {'code': 'INVALID_REFRESH_TOKEN', 'message': '登录已失效'});
      }
      return _json(401, {'code': 'UNAUTHORIZED', 'message': '未登录'});
    });

    await expectLater(
      client.get('/api/v1/me'),
      throwsA(isA<ApiException>()),
    );
    expect(await store.read(), isNull);
  });

  test('malformed refresh body clears tokens and fails', () async {
    final store = InMemoryTokenStore();
    await store.save(const AuthTokens(accessToken: 'old', refreshToken: 'r1'));
    final client = ApiClient(baseUrl: 'http://test', store: store);
    client.dio.httpClientAdapter = _FakeAdapter((options) {
      if (options.path.contains('/auth/refresh')) {
        return _json(200, {'unexpected': true});
      }
      return _json(401, {'code': 'UNAUTHORIZED', 'message': '未登录'});
    });

    await expectLater(
      client.get('/api/v1/me'),
      throwsA(isA<ApiException>()),
    );
    expect(await store.read(), isNull);
  });
}

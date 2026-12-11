# M1 Flutter 客户端骨架 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让手机端能注册/登录、看到今日时间线、输入一句话提交到 M1 后端（占位解析返回空活动），并具备 token 存储、401 自动刷新与失败提示。

**Architecture:** Flutter + Riverpod 依赖注入 + go_router 路由；`data/` 放模型、TokenStore、ApiClient、两个 Repository（接口 + HTTP 实现），`features/` 放页面；页面只依赖 Repository 接口，测试用 Fake 覆盖 Provider，不需要真机或网络。

**Tech Stack:** Flutter 3.41 / Dart 3.11 / flutter_riverpod / dio / go_router / flutter_secure_storage / uuid / intl；测试用 `flutter test` + `flutter analyze`。

**前置条件：** Flutter 3.41+、`flutter doctor` 的 Android 或 Chrome 至少一个可用（本机 Chrome 可用，且已装 Android SDK 35；Windows 桌面缺 Visual Studio，不要用 `-d windows`）。后端已在 `localhost:8000` 跑起来（M1 后端已完成）。

**目录约定：**
```
client/
  lib/
    main.dart  app.dart
    core/config.dart  core/theme.dart
    data/models.dart  token_store.dart  api_client.dart
    data/auth_repository.dart  entries_repository.dart
    state/providers.dart
    features/auth/{login_page,register_page}.dart
    features/today/{today_page,composer,entry_card}.dart
  test/
```

---

### Task 1: 创建工程 + 依赖 + 主题 + 应用骨架

**Files:**
- Create: `client/`（`flutter create` 生成）
- Modify: `client/pubspec.yaml`（`flutter pub add`）
- Create: `client/lib/core/config.dart`
- Create: `client/lib/core/theme.dart`
- Create: `client/lib/app.dart`
- Modify: `client/lib/main.dart`
- Create: `client/test/app_test.dart`
- Delete: `client/test/widget_test.dart`（模板测试）

- [ ] **Step 1: 写失败测试**

`client/test/app_test.dart`：
```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/app.dart';

void main() {
  testWidgets('app renders the login screen when signed out', (tester) async {
    await tester.pumpWidget(ProviderScope(child: const RecordApp(signedIn: false)));
    expect(find.text('记一下'), findsOneWidget);
    expect(find.text('登录'), findsWidgets);
  });
}
```

- [ ] **Step 2: 创建工程并确认失败**

```
cd E:\code\project\mycode\claudecode\record_myself
flutter create --org com.example --project-name record_myself --platforms android,ios,web client
cd client
flutter test test/app_test.dart
```
Expected: FAIL（`RecordApp` 不存在）。

- [ ] **Step 3: 加依赖并写实现**

```
cd client
flutter pub add dio flutter_riverpod go_router flutter_secure_storage uuid intl
```

`client/lib/core/config.dart`：
```dart
import 'package:flutter/foundation.dart';

const String _configuredBaseUrl = String.fromEnvironment('API_BASE_URL');

/// 后端地址：优先 `--dart-define=API_BASE_URL=...`，
/// 否则 web 用 127.0.0.1、Android 模拟器用 10.0.2.2（指向宿主机）。
String get apiBaseUrl {
  if (_configuredBaseUrl.isNotEmpty) return _configuredBaseUrl;
  return kIsWeb ? 'http://127.0.0.1:8000' : 'http://10.0.2.2:8000';
}
```

同时补平台网络配置（否则 release 包无法联网、Android 9+ 拦截明文 HTTP、iOS ATS 拦截）：
- `client/android/app/src/main/AndroidManifest.xml`：在 `<manifest>` 下加
  `<uses-permission android:name="android.permission.INTERNET"/>`，并在 `<application>` 上加
  `android:usesCleartextTraffic="true"`（仅开发期；M4 改回 HTTPS 后移除），`android:label` 改为「记一下」。
- `client/ios/Runner/Info.plist`：加
  ```xml
  <key>NSAppTransportSecurity</key>
  <dict>
      <key>NSAllowsLocalNetworking</key>
      <true/>
  </dict>
  ```
（M4 上 HTTPS 后移除这两个明文例外。）

`client/lib/core/theme.dart`：
```dart
import 'package:flutter/material.dart';

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF2E7D6F));
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    scaffoldBackgroundColor: scheme.surfaceContainerLowest,
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
      isDense: true,
    ),
    cardTheme: const CardThemeData(
      elevation: 0,
      margin: EdgeInsets.symmetric(vertical: 6),
    ),
  );
}
```
（若 `CardThemeData` 在当前 Flutter 版本不存在，用 `CardTheme`。）

`client/lib/app.dart`：
```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/theme.dart';
import 'features/auth/login_page.dart';
import 'features/auth/register_page.dart';
import 'features/today/today_page.dart';

class RecordApp extends ConsumerWidget {
  const RecordApp({super.key, required this.signedIn});

  final bool signedIn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = GoRouter(
      initialLocation: signedIn ? '/today' : '/login',
      routes: [
        GoRoute(
          path: '/login',
          builder: (context, state) => LoginPage(
            onLoggedIn: () => context.go('/today'),
            onRegister: () => context.go('/register'),
          ),
        ),
        GoRoute(
          path: '/register',
          builder: (context, state) => RegisterPage(
            onRegistered: () => context.go('/today'),
            onLogin: () => context.go('/login'),
          ),
        ),
        GoRoute(path: '/today', builder: (context, state) => const TodayPage()),
      ],
    );
    return MaterialApp.router(
      title: '记一下',
      theme: buildTheme(),
      routerConfig: router,
    );
  }
}
```

`client/lib/main.dart`：
```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';

void main() {
  runApp(ProviderScope(child: const RecordApp(signedIn: false)));
}
```
（Task 10 会改成读取本地 token 决定 `signedIn`。）

为让本任务可编译，先创建占位页面（Task 7/8 会替换成完整实现）：
`client/lib/features/auth/login_page.dart`：
```dart
import 'package:flutter/material.dart';

class LoginPage extends StatelessWidget {
  const LoginPage({super.key, required this.onLoggedIn, required this.onRegister});

  final VoidCallback onLoggedIn;
  final VoidCallback onRegister;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('记一下')),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('登录'),
            TextButton(onPressed: onRegister, child: const Text('注册')),
          ],
        ),
      ),
    );
  }
}
```
`client/lib/features/auth/register_page.dart`：同结构（标题「注册」，按钮「去登录」）。
`client/lib/features/today/today_page.dart`：`Scaffold(appBar: AppBar(title: const Text('今天')), body: const SizedBox());`

删除模板测试：
```bash
cd client
rm test/widget_test.dart   # PowerShell: Remove-Item test/widget_test.dart
```

- [ ] **Step 4: 确认通过**

```
cd client
flutter test test/app_test.dart
```
Expected: `All tests passed!`。

- [ ] **Step 5: 提交**

```bash
git add client
git commit -m "feat(client): scaffold flutter app with theme and router"
```

---

### Task 2: 数据模型（User / AuthTokens / Activity / Entry）

**Files:**
- Create: `client/lib/data/models.dart`
- Create: `client/test/models_test.dart`

- [ ] **Step 1: 写失败测试**

`client/test/models_test.dart`：
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/models.dart';

void main() {
  test('parses auth response', () {
    final json = {
      'user': {'id': 'u1', 'email': 'a@example.com', 'timezone': 'Asia/Shanghai'},
      'access_token': 'access',
      'refresh_token': 'refresh',
      'token_type': 'bearer',
    };
    final auth = AuthSession.fromJson(json);
    expect(auth.user.email, 'a@example.com');
    expect(auth.tokens.accessToken, 'access');
    expect(auth.tokens.refreshToken, 'refresh');
  });

  test('parses entry with empty activities', () {
    final entry = Entry.fromJson({
      'id': 'e1',
      'raw_text': '刚锻炼了30分钟',
      'input_at': '2026-11-16T04:30:00+00:00',
      'status': 'parsed',
      'activities': <dynamic>[],
    });
    expect(entry.rawText, '刚锻炼了30分钟');
    expect(entry.activities, isEmpty);
    expect(entry.status, 'parsed');
  });

  test('parses activity fields', () {
    final activity = Activity.fromJson({
      'id': 'a1',
      'occurred_at': '2026-11-16T11:40:00+08:00',
      'time_precision': 'minute',
      'time_of_day': 'exact',
      'title': '散步 30 分钟',
      'behavior_kind': 'did',
      'behavior_key': '散步',
      'category': '运动',
      'tags': ['锻炼'],
      'detail': '以散步为主',
      'duration_minutes': 30,
      'is_trivial': false,
      'components': [
        {'label': '散步', 'role': 'main'},
      ],
      'outcomes': ['神清气爽'],
      'intensity': 'low',
      'mood_score': 2,
      'mood_label': '神清气爽',
      'valence': 'positive',
      'source': 'ai',
      'version': 1,
    });
    expect(activity.title, '散步 30 分钟');
    expect(activity.durationMinutes, 30);
    expect(activity.components, hasLength(1));
    expect(activity.outcomes, ['神清气爽']);
  });
}
```

- [ ] **Step 2: 确认失败**

```
cd client
flutter test test/models_test.dart
```
Expected: FAIL（`models.dart` 不存在）。

- [ ] **Step 3: 写实现**

`client/lib/data/models.dart`：
```dart
class User {
  const User({required this.id, required this.email, required this.timezone});

  final String id;
  final String email;
  final String timezone;

  factory User.fromJson(Map<String, dynamic> json) => User(
        id: json['id'] as String,
        email: json['email'] as String,
        timezone: json['timezone'] as String,
      );
}

class AuthTokens {
  const AuthTokens({required this.accessToken, required this.refreshToken});

  final String accessToken;
  final String refreshToken;

  Map<String, dynamic> toJson() => {
        'access_token': accessToken,
        'refresh_token': refreshToken,
      };

  factory AuthTokens.fromJson(Map<String, dynamic> json) => AuthTokens(
        accessToken: json['access_token'] as String,
        refreshToken: json['refresh_token'] as String,
      );
}

class AuthSession {
  const AuthSession({required this.user, required this.tokens});

  final User user;
  final AuthTokens tokens;

  factory AuthSession.fromJson(Map<String, dynamic> json) => AuthSession(
        user: User.fromJson(json['user'] as Map<String, dynamic>),
        tokens: AuthTokens.fromJson(json),
      );
}

class ActivityComponent {
  const ActivityComponent({required this.label, required this.role});

  final String label;
  final String role;

  factory ActivityComponent.fromJson(Map<String, dynamic> json) =>
      ActivityComponent(label: json['label'] as String, role: json['role'] as String);
}

class Activity {
  const Activity({
    required this.id,
    required this.occurredAt,
    required this.timeOfDay,
    required this.title,
    required this.behaviorKind,
    required this.category,
    required this.tags,
    required this.components,
    required this.outcomes,
    required this.intensity,
    required this.source,
    required this.version,
    this.durationMinutes,
    this.moodScore,
    this.moodLabel,
    this.valence,
    this.detail,
  });

  final String id;
  final DateTime occurredAt;
  final String timeOfDay;
  final String title;
  final String behaviorKind;
  final String category;
  final List<String> tags;
  final List<ActivityComponent> components;
  final List<String> outcomes;
  final String intensity;
  final String source;
  final int version;
  final int? durationMinutes;
  final int? moodScore;
  final String? moodLabel;
  final String? valence;
  final String? detail;

  factory Activity.fromJson(Map<String, dynamic> json) => Activity(
        id: json['id'] as String,
        occurredAt: DateTime.parse(json['occurred_at'] as String),
        timeOfDay: json['time_of_day'] as String,
        title: json['title'] as String,
        behaviorKind: json['behavior_kind'] as String,
        category: json['category'] as String,
        tags: (json['tags'] as List<dynamic>).cast<String>(),
        components: (json['components'] as List<dynamic>)
            .map((item) => ActivityComponent.fromJson(item as Map<String, dynamic>))
            .toList(),
        outcomes: (json['outcomes'] as List<dynamic>).cast<String>(),
        intensity: json['intensity'] as String,
        source: json['source'] as String,
        version: json['version'] as int,
        durationMinutes: json['duration_minutes'] as int?,
        moodScore: json['mood_score'] as int?,
        moodLabel: json['mood_label'] as String?,
        valence: json['valence'] as String?,
        detail: json['detail'] as String?,
      );
}

class Entry {
  const Entry({
    required this.id,
    required this.rawText,
    required this.inputAt,
    required this.status,
    required this.activities,
  });

  final String id;
  final String rawText;
  final DateTime inputAt;
  final String status;
  final List<Activity> activities;

  factory Entry.fromJson(Map<String, dynamic> json) => Entry(
        id: json['id'] as String,
        rawText: json['raw_text'] as String,
        inputAt: DateTime.parse(json['input_at'] as String),
        status: json['status'] as String,
        activities: (json['activities'] as List<dynamic>)
            .map((item) => Activity.fromJson(item as Map<String, dynamic>))
            .toList(),
      );
}
```

- [ ] **Step 4: 确认通过**

```
cd client
flutter test test/models_test.dart
```
Expected: `All tests passed!`。

- [ ] **Step 5: 提交**

```bash
git add client
git commit -m "feat(client): add data models with json parsing"
```

---

### Task 3: TokenStore（安全存储 + 内存实现）

**Files:**
- Create: `client/lib/data/token_store.dart`
- Create: `client/test/token_store_test.dart`

- [ ] **Step 1: 写失败测试**

`client/test/token_store_test.dart`：
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/models.dart';
import 'package:record_myself/data/token_store.dart';

void main() {
  test('in-memory store roundtrip', () async {
    final store = InMemoryTokenStore();
    expect(await store.read(), isNull);
    await store.save(const AuthTokens(accessToken: 'a', refreshToken: 'r'));
    final tokens = await store.read();
    expect(tokens?.accessToken, 'a');
    expect(tokens?.refreshToken, 'r');
    await store.clear();
    expect(await store.read(), isNull);
  });
}
```

- [ ] **Step 2: 确认失败**

```
cd client
flutter test test/token_store_test.dart
```
Expected: FAIL（`token_store.dart` 不存在）。

- [ ] **Step 3: 写实现**

`client/lib/data/token_store.dart`：
```dart
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'models.dart';

abstract class TokenStore {
  Future<AuthTokens?> read();
  Future<void> save(AuthTokens tokens);
  Future<void> clear();
}

class SecureTokenStore implements TokenStore {
  SecureTokenStore(this._storage);

  static const _key = 'record_myself.auth_tokens';
  final FlutterSecureStorage _storage;

  @override
  Future<AuthTokens?> read() async {
    final raw = await _storage.read(key: _key);
    if (raw == null) return null;
    return AuthTokens.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  @override
  Future<void> save(AuthTokens tokens) =>
      _storage.write(key: _key, value: jsonEncode(tokens.toJson()));

  @override
  Future<void> clear() => _storage.delete(key: _key);
}

class InMemoryTokenStore implements TokenStore {
  AuthTokens? _tokens;

  @override
  Future<AuthTokens?> read() async => _tokens;

  @override
  Future<void> save(AuthTokens tokens) async => _tokens = tokens;

  @override
  Future<void> clear() async => _tokens = null;
}
```

- [ ] **Step 4: 确认通过**

```
cd client
flutter test test/token_store_test.dart
```
Expected: `All tests passed!`。

- [ ] **Step 5: 提交**

```bash
git add client
git commit -m "feat(client): add token store abstraction"
```

---

### Task 4: ApiClient（Dio + 注入 token + 401 刷新 + 错误映射）

**Files:**
- Create: `client/lib/data/api_client.dart`
- Create: `client/test/api_client_test.dart`

- [ ] **Step 1: 写失败测试**

`client/test/api_client_test.dart`：
```dart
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
}
```
（`client.dio` 需暴露为 getter，测试直接替换 `httpClientAdapter`。）

- [ ] **Step 2: 确认失败**

```
cd client
flutter test test/api_client_test.dart
```
Expected: FAIL（`api_client.dart` 不存在）。

- [ ] **Step 3: 写实现**

`client/lib/data/api_client.dart`：
```dart
import 'package:dio/dio.dart';

import 'models.dart';
import 'token_store.dart';

class ApiException implements Exception {
  const ApiException({required this.code, required this.message, this.statusCode});

  final String code;
  final String message;
  final int? statusCode;

  @override
  String toString() => 'ApiException($statusCode, $code): $message';
}

class ApiClient {
  ApiClient({required String baseUrl, required TokenStore store})
      : _store = store,
        dio = Dio(
          BaseOptions(
            baseUrl: baseUrl,
            connectTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 25),
            headers: {'Content-Type': 'application/json'},
          ),
        ) {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final tokens = await _store.read();
          if (tokens != null) {
            options.headers['Authorization'] = 'Bearer ${tokens.accessToken}';
          }
          handler.next(options);
        },
        onError: (error, handler) async {
          final status = error.response?.statusCode;
          final isRefreshCall = error.requestOptions.path.contains('/auth/refresh');
          if (status != 401 || isRefreshCall || error.requestOptions.extra['retried'] == true) {
            handler.next(error);
            return;
          }
          final refreshed = await _refresh();
          if (!refreshed) {
            handler.next(error);
            return;
          }
          final options = error.requestOptions;
          options.extra['retried'] = true;
          final tokens = await _store.read();
          if (tokens != null) {
            options.headers['Authorization'] = 'Bearer ${tokens.accessToken}';
          }
          try {
            final response = await dio.fetch<dynamic>(options);
            handler.resolve(response);
          } on DioException catch (retryError) {
            handler.next(retryError);
          }
        },
      ),
    );
  }

  final Dio dio;
  final TokenStore _store;
  Future<bool>? _refreshing;

  Future<bool> _refresh() {
    return _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);
  }

  Future<bool> _doRefresh() async {
    final tokens = await _store.read();
    if (tokens == null) return false;
    try {
      final response = await Dio(BaseOptions(baseUrl: dio.options.baseUrl)).post<Map<String, dynamic>>(
        '/api/v1/auth/refresh',
        data: {'refresh_token': tokens.refreshToken},
      );
      final data = response.data;
      if (data == null) return false;
      await _store.save(AuthTokens.fromJson(data));
      return true;
    } on DioException {
      await _store.clear();
      return false;
    }
  }

  Future<Map<String, dynamic>> get(String path, {Map<String, dynamic>? query}) async {
    try {
      final response = await dio.get<Map<String, dynamic>>(path, queryParameters: query);
      return response.data ?? <String, dynamic>{};
    } on DioException catch (error) {
      throw toApiException(error);
    }
  }

  Future<Map<String, dynamic>> post(String path, {Object? data}) async {
    try {
      final response = await dio.post<Map<String, dynamic>>(path, data: data);
      return response.data ?? <String, dynamic>{};
    } on DioException catch (error) {
      throw toApiException(error);
    }
  }

  Future<void> patch(String path, {Object? data}) async {
    try {
      await dio.patch<Map<String, dynamic>>(path, data: data);
    } on DioException catch (error) {
      throw toApiException(error);
    }
  }

  Future<void> delete(String path) async {
    try {
      await dio.delete<void>(path);
    } on DioException catch (error) {
      throw toApiException(error);
    }
  }
}
```

在 `main.dart` 或各处调用时把 `DioException` 转 `ApiException`：在 Repository 层统一包一层：
```dart
ApiException toApiException(Object error) {
  if (error is ApiException) return error;
  if (error is DioException) {
    final data = error.response?.data;
    if (data is Map<String, dynamic>) {
      return ApiException(
        code: data['code'] as String? ?? 'HTTP_ERROR',
        message: data['message'] as String? ?? '请求失败',
        statusCode: error.response?.statusCode,
      );
    }
    return ApiException(
      code: 'NETWORK_ERROR',
      message: error.message ?? '网络异常',
      statusCode: error.response?.statusCode,
    );
  }
  return ApiException(code: 'UNKNOWN', message: error.toString());
}
```
把 `toApiException` 放在 `api_client.dart` 末尾。

- [ ] **Step 4: 确认通过**

```
cd client
flutter test test/api_client_test.dart
```
Expected: `All tests passed!`（3 passed）。

- [ ] **Step 5: 提交**

```bash
git add client
git commit -m "feat(client): add api client with token injection and refresh retry"
```

---

### Task 5: AuthRepository + EntriesRepository（接口 + HTTP 实现）

**Files:**
- Create: `client/lib/data/auth_repository.dart`
- Create: `client/lib/data/entries_repository.dart`
- Create: `client/test/repositories_test.dart`

- [ ] **Step 1: 写失败测试**

`client/test/repositories_test.dart`：
```dart
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/api_client.dart';
import 'package:record_myself/data/auth_repository.dart';
import 'package:record_myself/data/entries_repository.dart';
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

  test('listByDate sends date and parses items', () async {
    final store = InMemoryTokenStore();
    final client = ApiClient(baseUrl: 'http://test', store: store);
    String? date;
    client.dio.httpClientAdapter = _FakeAdapter((options) {
      date = options.queryParameters['date'] as String?;
      return _json(200, {
        'items': [
          {
            'id': 'e1',
            'raw_text': '今天的',
            'input_at': '2026-11-16T04:30:00+00:00',
            'status': 'parsed',
            'activities': <dynamic>[],
          }
        ],
        'next_cursor': null,
      });
    });
    final repo = HttpEntriesRepository(client);

    final entries = await repo.listByDate(DateTime(2026, 11, 16));
    expect(date, '2026-11-16');
    expect(entries, hasLength(1));
  });
}
```

- [ ] **Step 2: 确认失败**

```
cd client
flutter test test/repositories_test.dart
```
Expected: FAIL。

- [ ] **Step 3: 写实现**

`client/lib/data/auth_repository.dart`：
```dart
import 'api_client.dart';
import 'models.dart';
import 'token_store.dart';

abstract class AuthRepository {
  Future<User> login(String email, String password);
  Future<User> register(String email, String password, String timezone);
  Future<void> logout();
}

class HttpAuthRepository implements AuthRepository {
  HttpAuthRepository(this._api, this._store);

  final ApiClient _api;
  final TokenStore _store;

  @override
  Future<User> login(String email, String password) async {
    try {
      final json = await _api.post(
        '/api/v1/auth/login',
        data: {'email': email, 'password': password},
      );
      final session = AuthSession.fromJson(json);
      await _store.save(session.tokens);
      return session.user;
    } catch (error) {
      throw toApiException(error);
    }
  }

  @override
  Future<User> register(String email, String password, String timezone) async {
    try {
      final json = await _api.post(
        '/api/v1/auth/register',
        data: {'email': email, 'password': password, 'timezone': timezone},
      );
      final session = AuthSession.fromJson(json);
      await _store.save(session.tokens);
      return session.user;
    } catch (error) {
      throw toApiException(error);
    }
  }

  @override
  Future<void> logout() async {
    final tokens = await _store.read();
    if (tokens != null) {
      try {
        await _api.post('/api/v1/auth/logout', data: {'refresh_token': tokens.refreshToken});
      } catch (_) {
        // 登出失败不阻塞本地清理
      }
    }
    await _store.clear();
  }
}
```

`client/lib/data/entries_repository.dart`：
```dart
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import 'api_client.dart';
import 'models.dart';

abstract class EntriesRepository {
  Future<List<Entry>> listByDate(DateTime date);
  Future<Entry> create(String text);
}

class HttpEntriesRepository implements EntriesRepository {
  HttpEntriesRepository(this._api);

  final ApiClient _api;
  final _uuid = const Uuid();
  final _dayFormat = DateFormat('yyyy-MM-dd');

  @override
  Future<List<Entry>> listByDate(DateTime date) async {
    try {
      final json = await _api.get(
        '/api/v1/entries',
        query: {'date': _dayFormat.format(date), 'limit': 100},
      );
      final items = json['items'] as List<dynamic>;
      return items.map((item) => Entry.fromJson(item as Map<String, dynamic>)).toList();
    } catch (error) {
      throw toApiException(error);
    }
  }

  @override
  Future<Entry> create(String text) async {
    try {
      final json = await _api.post(
        '/api/v1/entries',
        data: {'text': text, 'request_id': _uuid.v4()},
      );
      return Entry.fromJson(json);
    } catch (error) {
      throw toApiException(error);
    }
  }
}
```

- [ ] **Step 4: 确认通过**

```
cd client
flutter test test/repositories_test.dart
```
Expected: `All tests passed!`（4 passed）。

- [ ] **Step 5: 提交**

```bash
git add client
git commit -m "feat(client): add auth and entries repositories"
```

---

### Task 6: Providers 与 TodayController

**Files:**
- Modify: `client/lib/state/providers.dart`
- Create: `client/test/today_controller_test.dart`

- [ ] **Step 1: 写失败测试**

`client/test/today_controller_test.dart`：
```dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/entries_repository.dart';
import 'package:record_myself/data/models.dart';
import 'package:record_myself/state/providers.dart';

class _FakeEntriesRepository implements EntriesRepository {
  _FakeEntriesRepository(this.entries);

  List<Entry> entries;
  final created = <String>[];

  @override
  Future<List<Entry>> listByDate(DateTime date) async => entries;

  @override
  Future<Entry> create(String text) async {
    created.add(text);
    final entry = Entry(
      id: 'e${entries.length + 1}',
      rawText: text,
      inputAt: DateTime.now(),
      status: 'parsed',
      activities: const [],
    );
    entries = [entry, ...entries];
    return entry;
  }
}

void main() {
  test('loads today entries on build', () async {
    final fake = _FakeEntriesRepository([
      Entry(
        id: 'e1',
        rawText: '今天的第一条',
        inputAt: DateTime.now(),
        status: 'parsed',
        activities: const [],
      ),
    ]);
    final container = ProviderContainer(
      overrides: [entriesRepositoryProvider.overrideWithValue(fake)],
    );
    addTearDown(container.dispose);

    final entries = await container.read(todayControllerProvider.future);
    expect(entries.single.rawText, '今天的第一条');
  });

  test('send creates entry and reloads', () async {
    final fake = _FakeEntriesRepository([]);
    final container = ProviderContainer(
      overrides: [entriesRepositoryProvider.overrideWithValue(fake)],
    );
    addTearDown(container.dispose);

    await container.read(todayControllerProvider.future);
    await container.read(todayControllerProvider.notifier).send('刚跑了步');
    expect(fake.created, ['刚跑了步']);
    expect(container.read(todayControllerProvider).value, hasLength(1));
  });
}
```

- [ ] **Step 2: 确认失败**

```
cd client
flutter test test/today_controller_test.dart
```
Expected: FAIL（`entriesRepositoryProvider` / `todayControllerProvider` 不存在）。

- [ ] **Step 3: 写实现**

`client/lib/state/providers.dart`：
```dart
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config.dart';
import '../data/api_client.dart';
import '../data/auth_repository.dart';
import '../data/entries_repository.dart';
import '../data/models.dart';
import '../data/token_store.dart';

final tokenStoreProvider = Provider<TokenStore>((ref) {
  throw UnimplementedError('tokenStoreProvider must be overridden');
});

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(baseUrl: apiBaseUrl, store: ref.watch(tokenStoreProvider));
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return HttpAuthRepository(ref.watch(apiClientProvider), ref.watch(tokenStoreProvider));
});

final entriesRepositoryProvider = Provider<EntriesRepository>((ref) {
  return HttpEntriesRepository(ref.watch(apiClientProvider));
});

class TodayController extends AsyncNotifier<List<Entry>> {
  @override
  Future<List<Entry>> build() {
    return ref.watch(entriesRepositoryProvider).listByDate(DateTime.now());
  }

  Future<void> reload() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(build);
  }

  Future<Entry> send(String text) async {
    final entry = await ref.read(entriesRepositoryProvider).create(text);
    await reload();
    return entry;
  }
}

final todayControllerProvider =
    AsyncNotifierProvider<TodayController, List<Entry>>(TodayController.new);
```
（若当前 Riverpod 版本要求 `AsyncNotifierProvider<TodayController, List<Entry>>(TodayController.new)` 或 `AsyncNotifierProvider<TodayController, List<Entry>>(TodayController.new, name: ...)`，以当前版本为准；编译不过就按提示调整。）

- [ ] **Step 4: 确认通过**

```
cd client
flutter test test/today_controller_test.dart
```
Expected: `All tests passed!`（2 passed）。

- [ ] **Step 5: 提交**

```bash
git add client
git commit -m "feat(client): add providers and today controller"
```

---

### Task 7: 登录 / 注册页面

**Files:**
- Modify: `client/lib/features/auth/login_page.dart`
- Modify: `client/lib/features/auth/register_page.dart`
- Create: `client/test/auth_pages_test.dart`

- [ ] **Step 1: 写失败测试**

`client/test/auth_pages_test.dart`：
```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/auth_repository.dart';
import 'package:record_myself/data/models.dart';
import 'package:record_myself/features/auth/login_page.dart';
import 'package:record_myself/state/providers.dart';

class _FakeAuthRepository implements AuthRepository {
  _FakeAuthRepository(this.onLogin);

  final Future<User> Function(String email, String password) onLogin;

  @override
  Future<User> login(String email, String password) => onLogin(email, password);

  @override
  Future<User> register(String email, String password, String timezone) async =>
      throw UnimplementedError();

  @override
  Future<void> logout() async {}
}

Widget _wrap(Widget child, AuthRepository repository) => ProviderScope(
      overrides: [authRepositoryProvider.overrideWithValue(repository)],
      child: MaterialApp(home: child),
    );

void main() {
  testWidgets('login validates empty fields', (tester) async {
    final repository = _FakeAuthRepository((email, password) async =>
        throw StateError('should not be called'));
    await tester.pumpWidget(
      _wrap(LoginPage(onLoggedIn: () {}, onRegister: () {}), repository),
    );

    await tester.tap(find.text('登录'));
    await tester.pumpAndSettle();
    expect(find.text('请输入邮箱'), findsOneWidget);
    expect(find.text('请输入密码'), findsOneWidget);
  });

  testWidgets('login submits and calls callback', (tester) async {
    var loggedIn = false;
    final repository = _FakeAuthRepository((email, password) async {
      expect(email, 'a@example.com');
      expect(password, 'secret123');
      return const User(id: 'u1', email: 'a@example.com', timezone: 'Asia/Shanghai');
    });
    await tester.pumpWidget(
      _wrap(LoginPage(onLoggedIn: () => loggedIn = true, onRegister: () {}), repository),
    );

    await tester.enterText(find.byKey(const Key('emailField')), 'a@example.com');
    await tester.enterText(find.byKey(const Key('passwordField')), 'secret123');
    await tester.tap(find.byKey(const Key('submitButton')));
    await tester.pumpAndSettle();

    expect(loggedIn, isTrue);
  });

  testWidgets('login shows api error message', (tester) async {
    final repository = _FakeAuthRepository((email, password) async {
      throw const _FakeApiException();
    });
    await tester.pumpWidget(
      _wrap(LoginPage(onLoggedIn: () {}, onRegister: () {}), repository),
    );

    await tester.enterText(find.byKey(const Key('emailField')), 'a@example.com');
    await tester.enterText(find.byKey(const Key('passwordField')), 'secret123');
    await tester.tap(find.byKey(const Key('submitButton')));
    await tester.pumpAndSettle();

    expect(find.text('邮箱或密码错误'), findsOneWidget);
  });
}

class _FakeApiException implements Exception {
  const _FakeApiException();
}
```
（`_FakeApiException` 需要被 UI 映射成「邮箱或密码错误」——见实现里的错误文案映射。）

- [ ] **Step 2: 确认失败**

```
cd client
flutter test test/auth_pages_test.dart
```
Expected: FAIL（字段 key 与实现不存在）。

- [ ] **Step 3: 写实现**

`client/lib/features/auth/login_page.dart`：
```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/api_client.dart';
import '../../state/providers.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key, required this.onLoggedIn, required this.onRegister});

  final VoidCallback onLoggedIn;
  final VoidCallback onRegister;

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).login(_email.text.trim(), _password.text);
      widget.onLoggedIn();
    } catch (error) {
      setState(() {
        _error = error is ApiException
            ? (error.statusCode == 401 ? '邮箱或密码错误' : error.message)
            : '邮箱或密码错误';
      });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('记一下')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('记录今天做了什么', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
                const SizedBox(height: 24),
                TextFormField(
                  key: const Key('emailField'),
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: '邮箱'),
                  validator: (value) =>
                      (value == null || value.trim().isEmpty) ? '请输入邮箱' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('passwordField'),
                  controller: _password,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: '密码'),
                  validator: (value) =>
                      (value == null || value.isEmpty) ? '请输入密码' : null,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  key: const Key('submitButton'),
                  onPressed: _submitting ? null : _submit,
                  child: _submitting
                      ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('登录'),
                ),
                TextButton(
                  onPressed: widget.onRegister,
                  child: const Text('还没有账号？注册'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
```

`client/lib/features/auth/register_page.dart`：
```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/api_client.dart';
import '../../state/providers.dart';

class RegisterPage extends ConsumerStatefulWidget {
  const RegisterPage({super.key, required this.onRegistered, required this.onLogin});

  final VoidCallback onRegistered;
  final VoidCallback onLogin;

  @override
  ConsumerState<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends ConsumerState<RegisterPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).register(
            _email.text.trim(),
            _password.text,
            'Asia/Shanghai',
          );
      widget.onRegistered();
    } catch (error) {
      setState(() {
        _error = error is ApiException ? error.message : '注册失败，请重试';
      });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('创建账号')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  key: const Key('emailField'),
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: '邮箱'),
                  validator: (value) =>
                      (value == null || value.trim().isEmpty) ? '请输入邮箱' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('passwordField'),
                  controller: _password,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: '密码（至少 8 位）'),
                  validator: (value) {
                    if (value == null || value.isEmpty) return '请输入密码';
                    if (value.length < 8) return '密码至少 8 位';
                    return null;
                  },
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  key: const Key('submitButton'),
                  onPressed: _submitting ? null : _submit,
                  child: _submitting
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('注册'),
                ),
                TextButton(onPressed: widget.onLogin, child: const Text('已有账号？登录')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
```

- [ ] **Step 4: 确认通过**

```
cd client
flutter test test/auth_pages_test.dart
```
Expected: `All tests passed!`（3 passed）。

- [ ] **Step 5: 提交**

```bash
git add client
git commit -m "feat(client): add login and register pages"
```

---

### Task 8: 今日时间线（加载 / 空态 / 错误态 + 条目卡片）

**Files:**
- Create: `client/lib/features/today/entry_card.dart`
- Modify: `client/lib/features/today/today_page.dart`
- Create: `client/test/today_page_test.dart`

- [ ] **Step 1: 写失败测试**

`client/test/today_page_test.dart`：
```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/entries_repository.dart';
import 'package:record_myself/data/models.dart';
import 'package:record_myself/features/today/today_page.dart';
import 'package:record_myself/state/providers.dart';

class _FakeEntriesRepository implements EntriesRepository {
  _FakeEntriesRepository(this.entries, {this.error});

  final List<Entry> entries;
  final Object? error;

  @override
  Future<List<Entry>> listByDate(DateTime date) async {
    if (error != null) throw error!;
    return entries;
  }

  @override
  Future<Entry> create(String text) async => throw UnimplementedError();
}

Widget _wrap(EntriesRepository repository) => ProviderScope(
      overrides: [entriesRepositoryProvider.overrideWithValue(repository)],
      child: const MaterialApp(home: TodayPage()),
    );

void main() {
  testWidgets('shows entries', (tester) async {
    final repository = _FakeEntriesRepository([
      Entry(
        id: 'e1',
        rawText: '刚锻炼了30分钟',
        inputAt: DateTime.now(),
        status: 'parsed',
        activities: const [],
      ),
    ]);
    await tester.pumpWidget(_wrap(repository));
    await tester.pumpAndSettle();

    expect(find.text('刚锻炼了30分钟'), findsOneWidget);
  });

  testWidgets('shows empty state', (tester) async {
    await tester.pumpWidget(_wrap(_FakeEntriesRepository([])));
    await tester.pumpAndSettle();

    expect(find.textContaining('还没有记录'), findsOneWidget);
  });

  testWidgets('shows error and retry', (tester) async {
    await tester.pumpWidget(
      _wrap(_FakeEntriesRepository([], error: Exception('boom'))),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('加载失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  });
}
```

- [ ] **Step 2: 确认失败**

```
cd client
flutter test test/today_page_test.dart
```
Expected: FAIL。

- [ ] **Step 3: 写实现**

`client/lib/features/today/entry_card.dart`：
```dart
import 'package:flutter/material.dart';

import '../../data/models.dart';

class EntryCard extends StatelessWidget {
  const EntryCard({super.key, required this.entry});

  final Entry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  entry.status == 'failed' ? '解析失败' : '已记录',
                  style: theme.textTheme.labelSmall,
                ),
                const Spacer(),
                Text(
                  '${entry.inputAt.hour.toString().padLeft(2, '0')}:'
                  '${entry.inputAt.minute.toString().padLeft(2, '0')}',
                  style: theme.textTheme.labelSmall,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(entry.rawText, style: theme.textTheme.bodyLarge),
            if (entry.activities.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: entry.activities
                    .map((activity) => Chip(label: Text(activity.title)))
                    .toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
```

`client/lib/features/today/today_page.dart`：
```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/providers.dart';
import 'composer.dart';
import 'entry_card.dart';

class TodayPage extends ConsumerWidget {
  const TodayPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayControllerProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('今天')),
      body: Column(
        children: [
          Expanded(
            child: today.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('加载失败：$error'),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: () => ref.read(todayControllerProvider.notifier).reload(),
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
              data: (entries) {
                if (entries.isEmpty) {
                  return const Center(child: Text('今天还没有记录，说一句吧'));
                }
                return RefreshIndicator(
                  onRefresh: () => ref.read(todayControllerProvider.notifier).reload(),
                  child: ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: entries.length,
                    itemBuilder: (context, index) => EntryCard(entry: entries[index]),
                  ),
                );
              },
            ),
          ),
          const Composer(),
        ],
      ),
    );
  }
}
```

- [ ] **Step 4: 确认通过**

（`composer.dart` 在 Task 9 创建；为了让本任务能编译，先创建最小占位 Composer：`class Composer extends StatelessWidget { const Composer({super.key}); @override Widget build(...) => const SizedBox.shrink(); }`，Task 9 替换。）

```
cd client
flutter test test/today_page_test.dart
```
Expected: `All tests passed!`（3 passed）。

- [ ] **Step 5: 提交**

```bash
git add client
git commit -m "feat(client): add today timeline with loading empty and error states"
```

---

### Task 9: 输入框 Composer（发送 / 进行中 / 失败重试）

**Files:**
- Modify: `client/lib/features/today/composer.dart`
- Create: `client/test/composer_test.dart`

- [ ] **Step 1: 写失败测试**

`client/test/composer_test.dart`：
```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/entries_repository.dart';
import 'package:record_myself/data/models.dart';
import 'package:record_myself/features/today/composer.dart';
import 'package:record_myself/state/providers.dart';

class _FakeEntriesRepository implements EntriesRepository {
  _FakeEntriesRepository();

  final created = <String>[];

  @override
  Future<List<Entry>> listByDate(DateTime date) async => const [];

  @override
  Future<Entry> create(String text) async {
    created.add(text);
    return Entry(
      id: 'e1',
      rawText: text,
      inputAt: DateTime.now(),
      status: 'parsed',
      activities: const [],
    );
  }
}

void main() {
  testWidgets('sends text and clears input', (tester) async {
    final fake = _FakeEntriesRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [entriesRepositoryProvider.overrideWithValue(fake)],
        child: const MaterialApp(home: Scaffold(body: Composer())),
      ),
    );
    await tester.enterText(find.byKey(const Key('composerField')), '刚跑步了');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();

    expect(fake.created, ['刚跑步了']);
    expect(find.text('刚跑步了'), findsNothing);
  });

  testWidgets('does not send empty text', (tester) async {
    final fake = _FakeEntriesRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [entriesRepositoryProvider.overrideWithValue(fake)],
        child: const MaterialApp(home: Scaffold(body: Composer())),
      ),
    );
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    expect(fake.created, isEmpty);
  });
}
```

- [ ] **Step 2: 确认失败**

```
cd client
flutter test test/composer_test.dart
```
Expected: FAIL（`Composer` 无输入框/发送按钮）。

- [ ] **Step 3: 写实现**

`client/lib/features/today/composer.dart`：
```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/api_client.dart';
import '../../state/providers.dart';

class Composer extends ConsumerStatefulWidget {
  const Composer({super.key});

  @override
  ConsumerState<Composer> createState() => _ComposerState();
}

class _ComposerState extends ConsumerState<Composer> {
  final _controller = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await ref.read(todayControllerProvider.notifier).send(text);
      _controller.clear();
    } catch (error) {
      final message = error is ApiException ? error.message : '发送失败，请重试';
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                key: const Key('composerField'),
                controller: _controller,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.newline,
                decoration: const InputDecoration(hintText: '说一句今天做了什么…'),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              key: const Key('sendButton'),
              onPressed: _sending ? null : _send,
              icon: _sending
                  ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.send),
            ),
          ],
        ),
      ),
    );
  }
}
```

- [ ] **Step 4: 确认通过**

```
cd client
flutter test test/composer_test.dart
```
Expected: `All tests passed!`（2 passed）。

- [ ] **Step 5: 提交**

```bash
git add client
git commit -m "feat(client): add composer with send state and error feedback"
```

---

### Task 10: 接线 + 后端 CORS（开发用）+ 全量验证

**Files:**
- Modify: `client/lib/main.dart`（读取本地 token 决定初始页面，并注入 TokenStore）
- Modify: `backend/app/main.py`（CORS 中间件）
- Create: `backend/tests/test_cors.py`
- Create: `client/README.md`

- [ ] **Step 1: 写后端 CORS 失败测试**

`backend/tests/test_cors.py`：
```python
async def test_cors_preflight_allows_localhost(client):
    resp = await client.options(
        "/api/v1/entries",
        headers={
            "Origin": "http://localhost:1234",
            "Access-Control-Request-Method": "POST",
            "Access-Control-Request-Headers": "authorization,content-type",
        },
    )
    assert resp.status_code == 200
    assert resp.headers["access-control-allow-origin"] == "*"
```

- [ ] **Step 2: 确认失败**

```
cd backend
uv run pytest tests/test_cors.py -v
```
Expected: FAIL（无 CORS 头）。

- [ ] **Step 3: 加 CORS + README**

`backend/app/main.py` 在 `app = FastAPI(...)` 之后加：
```python
from fastapi.middleware.cors import CORSMiddleware

    app.add_middleware(
        CORSMiddleware,
        allow_origins=["*"],
        allow_methods=["*"],
        allow_headers=["*"],
    )
```
（仅开发期放开；M4 上线前收紧为具体域名，写进 M4 计划。）

`client/lib/main.dart` 改为读取本地 token 决定初始页：
```dart
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'app.dart';
import 'data/token_store.dart';
import 'state/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = kIsWeb
      ? InMemoryTokenStore()
      : SecureTokenStore(const FlutterSecureStorage());
  final tokens = await store.read();
  runApp(
    ProviderScope(
      overrides: [tokenStoreProvider.overrideWithValue(store)],
      child: RecordApp(signedIn: tokens != null),
    ),
  );
}
```

`client/README.md`：
```markdown
# 记一下 · Flutter 客户端（M1）

## 运行

后端先启动（见 `backend/README.md`），然后：

```bash
cd client
flutter pub get
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8000
```

Android 模拟器：
```bash
flutter run -d emulator-5554 --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

真机：把 `API_BASE_URL` 换成电脑局域网 IP，并确保手机与电脑在同一网络。

## 测试

```bash
cd client
flutter analyze
flutter test
```

## M1 范围

- 登录 / 注册
- 今日时间线（加载 / 空态 / 错误重试）
- 一句话输入（发送中状态、失败提示、request_id 幂等）
- token 安全存储 + 401 自动刷新重试
- 不含：活动编辑、周/月统计、AI 总结（M2/M3）
```

- [ ] **Step 4: 全量验证**

```
cd backend
uv run pytest -q          # 期望 62 passed
cd ../client
flutter analyze           # 期望 No issues found!
flutter test              # 期望 All tests passed!
```

可选端到端（Chrome）：
```
cd backend && uv run uvicorn app.main:app --port 8000   # 终端 1
cd client && flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8000   # 终端 2
```
手动走：注册 → 登录 → 输入"刚跑步了" → 时间线出现一条「已记录」卡片。

- [ ] **Step 5: 提交**

```bash
git add backend/app/main.py backend/tests/test_cors.py client/README.md
git commit -m "feat: enable dev cors and document client run steps"
```

---

## 验收清单（M1 客户端）

- [ ] `flutter analyze` 无 issue
- [ ] `flutter test` 全绿（模型 / token / api client / 仓库 / 控制器 / 三个页面 / 输入框）
- [ ] 未登录启动进登录页；登录成功进今日页
- [ ] 今日页有加载、空态、错误重试三种状态
- [ ] 输入一句话能提交，发送中禁用按钮，失败有提示
- [ ] 同一次提交带唯一 `request_id`（重试不会产生重复条目）
- [ ] access token 过期时自动刷新一次并重试，刷新失败清空本地登录态

---

## 执行偏差记录（落地时对计划的修订）

1. **网络配置**：piBaseUrl 改为按平台取默认值（web 127.0.0.1、Android 模拟器 10.0.2.2），并补 Android INTERNET 权限 + usesCleartextTraffic（仅开发）、iOS NSAllowsLocalNetworking。
2. **幂等键与文本绑定**：Composer 维护 _pendingText，文本变化即换新 equest_id，避免"改文案重发"被服务端当成旧请求而丢弃；EntriesRepository.create / TodayController.send 均增加可选 equestId。
3. **刷新不丢列表**：TodayController.reload() 用 copyWithPrevious 保留旧数据；TodayPage 有旧数据时即使 hasError 也继续渲染列表；send() 成功后直接把新条目插到列表头，不再整页 reload。
4. **401 刷新失败处理**：只有服务端 4xx 拒绝时清空本地 token；网络抖动保留 token；刷新响应缺字段时清 token，避免无限 401 循环。
5. **后端 CORS**：llow_origins=['*'] 仅开发期使用，M4 收敛为白名单（已记入 M4 技术债）。
6. **未覆盖的已知限制（进 M2 首周）**：会话失效后没有全局跳登录出口；注册时区硬编码 Asia/Shanghai；components 等字段强转解析过脆；listByDate 固定 limit=100 忽略 
ext_cursor。
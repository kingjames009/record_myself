import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/api_client.dart';
import 'package:record_myself/data/auth_repository.dart';
import 'package:record_myself/data/models.dart';
import 'package:record_myself/features/auth/login_page.dart';
import 'package:record_myself/features/auth/register_page.dart';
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

class _FakeRegisterRepository implements AuthRepository {
  _FakeRegisterRepository(this.onRegister);

  final Future<User> Function(String email, String password, String timezone) onRegister;

  @override
  Future<User> login(String email, String password) async =>
      throw UnimplementedError();

  @override
  Future<User> register(String email, String password, String timezone) =>
      onRegister(email, password, timezone);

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

  testWidgets('register validates short password', (tester) async {
    final repository = _FakeAuthRepository((email, password) async => throw StateError('no'));
    await tester.pumpWidget(
      _wrap(RegisterPage(onRegistered: () {}, onLogin: () {}), repository),
    );
    await tester.enterText(find.byKey(const Key('emailField')), 'a@example.com');
    await tester.enterText(find.byKey(const Key('passwordField')), '123');
    await tester.tap(find.byKey(const Key('submitButton')));
    await tester.pumpAndSettle();
    expect(find.text('密码至少 8 位'), findsOneWidget);
  });

  testWidgets('register success calls callback', (tester) async {
    var registered = false;
    final repository = _FakeRegisterRepository((email, password, timezone) async {
      expect(email, 'a@example.com');
      expect(password, 'secret123');
      expect(timezone, 'Asia/Shanghai');
      return const User(id: 'u1', email: 'a@example.com', timezone: 'Asia/Shanghai');
    });
    await tester.pumpWidget(
      _wrap(RegisterPage(onRegistered: () => registered = true, onLogin: () {}), repository),
    );
    await tester.enterText(find.byKey(const Key('emailField')), 'a@example.com');
    await tester.enterText(find.byKey(const Key('passwordField')), 'secret123');
    await tester.tap(find.byKey(const Key('submitButton')));
    await tester.pumpAndSettle();
    expect(registered, isTrue);
  });

  testWidgets('register shows email taken error', (tester) async {
    final repository = _FakeRegisterRepository(
      (email, password, timezone) async => throw const ApiException(
        code: 'EMAIL_TAKEN',
        message: '该邮箱已注册',
        statusCode: 409,
      ),
    );
    await tester.pumpWidget(
      _wrap(RegisterPage(onRegistered: () {}, onLogin: () {}), repository),
    );
    await tester.enterText(find.byKey(const Key('emailField')), 'a@example.com');
    await tester.enterText(find.byKey(const Key('passwordField')), 'secret123');
    await tester.tap(find.byKey(const Key('submitButton')));
    await tester.pumpAndSettle();
    expect(find.text('该邮箱已注册'), findsOneWidget);
  });
}

class _FakeApiException implements Exception {
  const _FakeApiException();
}

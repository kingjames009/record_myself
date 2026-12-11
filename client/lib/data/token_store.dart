import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

abstract class TokenStore {
  Future<AuthTokens?> read();
  Future<void> save(AuthTokens tokens);
  Future<void> clear();
}

/// Web 端使用 localStorage（通过 shared_preferences）。
///
/// `flutter_secure_storage` 的 Web 实现依赖 WebCrypto，而 WebCrypto 只在安全上下文
/// （HTTPS / localhost）可用；当前以 HTTP + IP 部署时无法持久化 token，刷新即掉登录。
/// localStorage 在 HTTP 下可用，代价是 token 暴露给同源的 JS（与 HTTP 明文传输同级风险）。
class PreferencesTokenStore implements TokenStore {
  static const _key = 'record_myself.auth_tokens';

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  @override
  Future<AuthTokens?> read() async {
    try {
      final raw = (await _prefs).getString(_key);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        await clear();
        return null;
      }
      return AuthTokens.fromJson(decoded);
    } catch (_) {
      await clear();
      return null;
    }
  }

  @override
  Future<void> save(AuthTokens tokens) async {
    await (await _prefs).setString(_key, jsonEncode(tokens.toJson()));
  }

  @override
  Future<void> clear() async {
    await (await _prefs).remove(_key);
  }
}

class SecureTokenStore implements TokenStore {
  SecureTokenStore(this._storage);

  static const _key = 'record_myself.auth_tokens';
  final FlutterSecureStorage _storage;

  @override
  Future<AuthTokens?> read() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        await clear();
        return null;
      }
      return AuthTokens.fromJson(decoded);
    } catch (_) {
      await clear();
      return null;
    }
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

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

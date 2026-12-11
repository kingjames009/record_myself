import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/models.dart';
import 'package:record_myself/data/token_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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

  test('web store persists tokens across instances', () async {
    SharedPreferences.setMockInitialValues({});
    const tokens = AuthTokens(accessToken: 'access-1', refreshToken: 'refresh-1');

    await PreferencesTokenStore().save(tokens);
    final restored = await PreferencesTokenStore().read();

    expect(restored?.accessToken, 'access-1');
    expect(restored?.refreshToken, 'refresh-1');
  });

  test('web store clear removes persisted tokens', () async {
    SharedPreferences.setMockInitialValues({});
    final store = PreferencesTokenStore();
    await store.save(const AuthTokens(accessToken: 'a', refreshToken: 'r'));

    await store.clear();

    expect(await store.read(), isNull);
  });
}

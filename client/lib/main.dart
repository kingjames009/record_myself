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
      ? PreferencesTokenStore()
      : SecureTokenStore(const FlutterSecureStorage());
  final tokens = await store.read();
  runApp(
    ProviderScope(
      overrides: [tokenStoreProvider.overrideWithValue(store)],
      child: RecordApp(signedIn: tokens != null),
    ),
  );
}

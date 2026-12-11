import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/models.dart';
import 'package:record_myself/data/settings_repository.dart';
import 'package:record_myself/features/settings/settings_page.dart';
import 'package:record_myself/state/providers.dart';

class _FakeSettingsRepository implements SettingsRepository {
  _FakeSettingsRepository(this.user);

  final User user;
  String? savedStart;
  String? savedEnd;

  @override
  Future<User> me() async => user;

  @override
  Future<User> updateDayWindow({String? start, String? end}) async {
    savedStart = start;
    savedEnd = end;
    return user;
  }
}

Widget _wrap(SettingsRepository repo) => ProviderScope(
      overrides: [settingsRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        home: SettingsPage(onLoggedOut: () {}),
      ),
    );

void main() {
  testWidgets('saves the enabled window', (tester) async {
    final fake = _FakeSettingsRepository(
      const User(
        id: 'u1',
        email: 'a@example.com',
        timezone: 'Asia/Shanghai',
        dayWindowStart: '06:00',
        dayWindowEnd: '22:00',
      ),
    );
    await tester.pumpWidget(_wrap(fake));
    await tester.pumpAndSettle();

    expect(find.text('06:00'), findsOneWidget);
    expect(find.text('22:00'), findsOneWidget);

    await tester.tap(find.byKey(const Key('windowSaveButton')));
    await tester.pumpAndSettle();

    expect(fake.savedStart, '06:00');
    expect(fake.savedEnd, '22:00');
  });

  testWidgets('clears the window when disabled', (tester) async {
    final fake = _FakeSettingsRepository(
      const User(id: 'u1', email: 'a@example.com', timezone: 'Asia/Shanghai'),
    );
    await tester.pumpWidget(_wrap(fake));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('windowSaveButton')));
    await tester.pumpAndSettle();

    expect(fake.savedStart, isNull);
    expect(fake.savedEnd, isNull);
  });
}

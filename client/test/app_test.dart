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

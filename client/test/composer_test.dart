import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/models.dart';
import 'package:record_myself/features/today/composer.dart';

class _FakeSender {
  _FakeSender({this.failFirst = false});

  final bool failFirst;
  final created = <String>[];
  final requestIds = <String?>[];
  int _calls = 0;

  Future<Entry> call(String text, {String? requestId}) async {
    _calls += 1;
    created.add(text);
    requestIds.add(requestId);
    if (failFirst && _calls == 1) {
      throw Exception('network down');
    }
    return Entry(
      id: 'e$_calls',
      rawText: text,
      inputAt: DateTime.now(),
      status: 'parsed',
      activities: const [],
    );
  }
}

Widget _wrap(_FakeSender sender) => MaterialApp(
      home: Scaffold(body: Composer(onSend: sender.call)),
    );

void main() {
  testWidgets('sends text and clears input', (tester) async {
    final sender = _FakeSender();
    await tester.pumpWidget(_wrap(sender));
    await tester.enterText(find.byKey(const Key('composerField')), '刚跑步了');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();

    expect(sender.created, ['刚跑步了']);
    expect(find.text('刚跑步了'), findsNothing);
  });

  testWidgets('does not send empty text', (tester) async {
    final sender = _FakeSender();
    await tester.pumpWidget(_wrap(sender));
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    expect(sender.created, isEmpty);
  });

  testWidgets('shows the visible 500-character counter', (tester) async {
    final sender = _FakeSender();
    await tester.pumpWidget(_wrap(sender));

    expect(find.text('0/500'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('composerField')), '刚跑步了');
    await tester.pump();

    expect(find.text('4/500'), findsOneWidget);
  });

  testWidgets('caps input at 500 characters', (tester) async {
    final sender = _FakeSender();
    await tester.pumpWidget(_wrap(sender));
    await tester.enterText(
      find.byKey(const Key('composerField')),
      List.filled(501, '字').join(),
    );
    await tester.pump();

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.maxLength, 500);
    expect(field.controller!.text.length, 500);
    // The cap is visible, not a silent truncation.
    expect(find.text('500/500'), findsOneWidget);
  });

  testWidgets('retry reuses the same request_id', (tester) async {
    final sender = _FakeSender(failFirst: true);
    await tester.pumpWidget(_wrap(sender));
    await tester.enterText(find.byKey(const Key('composerField')), '刚跑步了');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();

    expect(sender.requestIds, hasLength(2));
    expect(sender.requestIds.first, isNotNull);
    expect(sender.requestIds.first, sender.requestIds.last);
  });

  testWidgets('changing text after failure generates a new request_id',
      (tester) async {
    final sender = _FakeSender(failFirst: true);
    await tester.pumpWidget(_wrap(sender));
    await tester.enterText(find.byKey(const Key('composerField')), '第一条');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('composerField')),
      '完全不同的第二条',
    );
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();

    expect(sender.requestIds, hasLength(2));
    expect(sender.requestIds.first, isNot(sender.requestIds.last));
  });

  testWidgets('continues the previous activity', (tester) async {
    final sender = _FakeSender();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Composer(
            onSend: sender.call,
            continuationTitle: '学习《动手学深度学习》',
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('continueChip')), findsOneWidget);
    await tester.tap(find.byKey(const Key('continueChip')));
    await tester.pump();

    final field = tester.widget<TextField>(find.byKey(const Key('composerField')));
    expect(field.controller!.text, '继续「学习《动手学深度学习》」，');
  });
}

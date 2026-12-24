import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

void main() {
  testWidgets('under a host without a style, text is the theme\'s', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: EditorTextCheck.unrooted(
          Builder(
            builder: (context) =>
                EditorTextRoot.wrap(context, const Text('Done')),
          ),
        ),
      ),
    );

    EditorTextCheck.expectRooted(tester);
  });

  testWidgets('the host\'s font family carries into a pushed route', (
    tester,
  ) async {
    late BuildContext pusher;
    await tester.pumpWidget(
      MaterialApp(
        home: DefaultTextStyle(
          style: const TextStyle(fontFamily: 'Host', fontSize: 15),
          child: Builder(
            builder: (context) {
              pusher = context;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    final style = EditorTextRoot.styleOf(pusher);
    final route = Navigator.of(pusher).push(
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) =>
            EditorTextRoot.over(style, const Text('Done')),
      ),
    );
    unawaited(route);
    await tester.pumpAndSettle();

    EditorTextCheck.expectRooted(tester);
    final text = tester.widget<RichText>(find.byType(RichText));
    expect(text.text.style?.fontFamily, 'Host');
  });

  testWidgets('the check fails on a surface without a root', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: EditorTextCheck.unrooted(const Text('Done'))),
    );

    expect(
      () => EditorTextCheck.expectRooted(tester),
      throwsA(isA<TestFailure>()),
    );
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

/// A host without a text style, with a field and a button that opens a sheet.
class _Host extends StatelessWidget {
  const _Host({required this.opened, this.tokens = const EditorSheetTokens()});

  final EditorSheetTokens tokens;

  final List<Object?> opened;

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: EditorTextCheck.unrooted(
      Builder(
        builder: (context) => Column(
          children: [
            const Material(child: TextField()),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () async => opened.add(
                await EditorSheet.show<int>(
                  context,
                  barrierLabel: 'Close',
                  tokens: tokens,
                  builder: (context) => SizedBox(
                    height: 200,
                    child: EditorPress(
                      label: 'Take',
                      onPressed: () => Navigator.of(context).pop(7),
                      child: const Text('Take it'),
                    ),
                  ),
                ),
              ),
              child: const SizedBox(width: 100, height: 40, key: Key('open')),
            ),
          ],
        ),
      ),
    ),
  );
}

void main() {
  late List<Object?> closed;

  setUp(() => closed = []);

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(_Host(opened: closed));
    await tester.tap(find.byKey(const Key('open')));
    await tester.pumpAndSettle();
    expect(find.text('Take it'), findsOneWidget);
  }

  testWidgets('starts its text from a root, whatever is around the opener', (
    tester,
  ) async {
    await open(tester);

    EditorTextCheck.expectRooted(
      tester,
      within: find.ancestor(
        of: find.text('Take it'),
        matching: find.byType(EditorPress),
      ),
    );
  });

  testWidgets('as a box it stands in the middle, and fades there', (
    tester,
  ) async {
    await tester.pumpWidget(
      _Host(opened: closed, tokens: EditorSheetTokens.$Desktop),
    );
    await tester.tap(find.byKey(const Key('open')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final content = find.byType(EditorPress);
    final box = find
        .ancestor(of: content, matching: find.byType(ConstrainedBox))
        .last;
    final early = tester.getCenter(content);
    await tester.pumpAndSettle();
    expect(tester.getCenter(content), early);
    final place = tester.getRect(content);
    expect((place.top - 16 + place.bottom) / 2, 300);
    expect(tester.getCenter(box).dx, 400);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(content, findsNothing);
    expect(closed, [null]);
  });

  testWidgets('returns what it is closed with, or nothing for a tap beside it '
      'and for back', (tester) async {
    await open(tester);
    await tester.tap(find.text('Take it'));
    await tester.pumpAndSettle();
    expect(closed, [7]);

    await open(tester);
    await tester.tapAt(const Offset(400, 200));
    await tester.pumpAndSettle();
    expect(find.text('Take it'), findsNothing);

    await open(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(closed, [7, null, null]);
  });

  testWidgets('is pulled down to close, and comes back from less', (
    tester,
  ) async {
    await open(tester);
    final top = tester.getTopLeft(find.byType(SingleChildScrollView));
    final handle = Offset(400, top.dy + 12);

    final short = await tester.startGesture(handle);
    await short.moveBy(const Offset(0, 40));
    await short.moveBy(const Offset(0, 20));
    await tester.pump();
    expect(
      tester.getTopLeft(find.byType(SingleChildScrollView)).dy,
      greaterThan(top.dy + 10),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await short.up();
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.byType(SingleChildScrollView)).dy,
      closeTo(top.dy, 0.01),
    );

    await tester.flingFrom(handle, const Offset(0, 120), 1500);
    await tester.pumpAndSettle();
    expect(closed, [null]);
  });

  testWidgets('a burst of taps opens one', (tester) async {
    await tester.pumpWidget(_Host(opened: closed));
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.byKey(const Key('open')), warnIfMissed: false);
    }
    await tester.pumpAndSettle();
    expect(find.text('Take it'), findsOneWidget);

    await tester.tap(find.text('Take it'));
    await tester.pumpAndSettle();
    expect(find.text('Take it'), findsNothing);
    expect(closed.last, 7);
  });

  testWidgets('closes the keyboard when it opens, and does not bring it back', (
    tester,
  ) async {
    await tester.pumpWidget(_Host(opened: closed));
    await tester.showKeyboard(find.byType(TextField));
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.tap(find.byKey(const Key('open')));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);

    await tester.tap(find.text('Take it'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('keeps clear of the keyboard and is no wider than it should be', (
    tester,
  ) async {
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
    addTearDown(tester.view.reset);
    await open(tester);

    final sheet = tester.getRect(find.byType(SingleChildScrollView));
    expect(sheet.bottom, 600 - 600 / tester.view.devicePixelRatio);
    expect(sheet.width, 440);
    expect(sheet.center.dx, 400);
  });
}

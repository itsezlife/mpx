import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'skin_finders.dart';

const EditorLook _look = EditorLook.$Desktop;

/// Shows [child] at the middle of a page, [width] wide and as high as a bar.
Future<void> _show(
  WidgetTester tester,
  Widget child, {
  double width = 418,
  TextDirection direction = TextDirection.ltr,
}) => tester.pumpWidget(
  MaterialApp(
    home: Directionality(
      textDirection: direction,
      child: Builder(
        builder: (context) => EditorTextRoot.wrap(
          context,
          Center(
            child: SizedBox(width: width, height: 48, child: child),
          ),
        ),
      ),
    ),
  ),
);

Widget _box(int id, double width) =>
    SizedBox(key: ValueKey(id), width: width, height: 48);

void main() {
  // Where each child starts and ends, from the bar's left edge.
  List<(double, double)> places(WidgetTester tester, int count) {
    final left = tester.getRect(find.byType(EditorWindowBar)).left;
    return [
      for (var id = 0; id < count; id++)
        if (tester.getRect(find.byKey(ValueKey(id))) case final rect)
          (rect.left - left, rect.right - left),
    ];
  }

  for (final (name, direction, widths, expected) in [
    (
      'what is in the middle is in the middle, whatever is at the ends',
      TextDirection.ltr,
      [90.0, 48.0, 70.0],
      [(0.0, 90.0), (185.0, 233.0), (348.0, 418.0)],
    ),
    (
      'from right to left it is the mirror of that',
      TextDirection.rtl,
      [90.0, 48.0, 70.0],
      [(328.0, 418.0), (185.0, 233.0), (0.0, 70.0)],
    ),
    ('one alone is in the middle', TextDirection.ltr, [48.0], [(185.0, 233.0)]),
    (
      'where the wider places do not fit each has its own, with even gaps',
      TextDirection.ltr,
      [200.0, 48.0, 48.0, 48.0, 48.0],
      [
        (0.0, 200.0),
        (206.5, 254.5),
        (261.0, 309.0),
        (315.5, 363.5),
        (370.0, 418.0),
      ],
    ),
  ]) {
    testWidgets(name, (tester) async {
      await _show(
        tester,
        EditorWindowBar(
          look: _look,
          children: [for (final (id, width) in widths.indexed) _box(id, width)],
        ),
        direction: direction,
      );
      expect(places(tester, widths.length), expected);
    });
  }

  testWidgets('a full bar takes the room beside the signs, and nothing is '
      'out of it', (tester) async {
    for (final width in [418.0, 320.0, 240.0]) {
      await _show(
        tester,
        width: width,
        EditorWindowBar(
          look: _look,
          children: [
            EditorWindowWord(label: 'Cancel', look: _look, onPressed: () {}),
            for (var i = 0; i < 6; i++)
              EditorWindowGlyph(
                glyph: _look.glyphs.mirror,
                label: '$i',
                look: _look,
                onPressed: () {},
              ),
            EditorWindowWord(label: 'Done', look: _look, onPressed: () {}),
          ],
        ),
      );
      expect(tester.takeException(), isNull, reason: '$width');
      final bar = tester.getRect(find.byType(EditorWindowBar));
      var end = bar.left;
      for (final button in find.byType(EditorPress).evaluate()) {
        final rect = tester.getRect(find.byWidget(button.widget));
        expect(rect.left, greaterThanOrEqualTo(end - 0.01), reason: '$width');
        end = rect.right;
      }
      expect(end, lessThanOrEqualTo(bar.right + 0.01));
    }
  });

  testWidgets('a word gets its plate under a pointer, and loses it', (
    tester,
  ) async {
    await _show(
      tester,
      EditorWindowBar(
        look: _look,
        children: [
          EditorWindowWord(label: 'Cancel', look: _look, onPressed: () {}),
        ],
      ),
    );
    Color plate() => tester
        .widget<ColoredBox>(
          find.descendant(
            of: findPress('Cancel'),
            matching: find.byType(ColoredBox),
          ),
        )
        .color;
    expect(plate().a, 0);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(findPress('Cancel')));
    await tester.pumpAndSettle();
    expect(plate(), _look.tokens.window.wordHover);
    expect(tester.getSize(findPress('Cancel')).height, 40);
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(plate().a, 0);
  });

  testWidgets('a sign that plays does so once under a pointer, and is back '
      'when that leaves', (tester) async {
    Widget button({bool isStill = false}) => MediaQuery(
      data: MediaQueryData(disableAnimations: isStill),
      child: EditorWindowGlyph(
        glyph: _look.draw.glyphs.eraser,
        label: 'Eraser',
        look: _look,
        onPressed: () {},
      ),
    );
    double shift() => tester
        .widget<Transform>(
          find.descendant(
            of: find.byType(EditorGlyphView).first,
            matching: find.byType(Transform),
          ),
        )
        .transform
        .getTranslation()
        .x;
    await _show(tester, button());
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    final center = tester.getCenter(findPress('Eraser'));

    await mouse.moveTo(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 175));
    expect(shift(), lessThan(-2));
    await tester.pump(const Duration(milliseconds: 175));
    // It does not go on.
    for (var i = 0; i < 4; i++) {
      expect(shift(), closeTo(0, 0.01));
      await tester.pump(const Duration(milliseconds: 90));
    }

    await mouse.moveTo(Offset.zero);
    await tester.pump();
    await mouse.moveTo(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 175));
    expect(shift(), lessThan(-2));
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    await tester.pump();
    expect(shift(), 0);

    await _show(tester, button(isStill: true));
    await mouse.moveTo(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 175));
    expect(shift(), 0);
  });
}

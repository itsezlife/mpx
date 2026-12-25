import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'skin_driver.dart';
import 'skin_finders.dart';
import 'window_driver.dart';

const _draw = EditorDrawLabels();

final Finder _align = find.byWidgetPredicate(
  (it) => it is EditorPress && it.label.startsWith('${_draw.align}, '),
);

void main() {
  group('the brushes and the look of a text', () {
    for (final (form, open) in [
      ('a window', (WidgetTester tester) => tester.openPaint()),
      (
        'a phone',
        (WidgetTester tester) async {
          final driver = await tester.openSkin();
          await tester.goInto(driver, EditTool.brush);
          return driver;
        },
      ),
    ]) {
      testWidgets('are never there together in $form', (tester) async {
        final driver = await open(tester);
        final (brush, text) = (findPress(_draw.pen), _align);
        expect(brush, findsOneWidget);
        final actions = EditorDrawActions(driver.surface);
        for (final (go, to) in [
          (actions.addText, text),
          (
            () => actions.takeBrush(driver.session.session.paint.brushes.first),
            brush,
          ),
        ]) {
          go();
          await tester.pump();
          for (var time = 0; time <= 320; time += 10) {
            final there = brush.evaluate().length + text.evaluate().length;
            expect(there, lessThan(2), reason: 'after $time ms');
            await tester.pump(const Duration(milliseconds: 10));
          }
          expect(to, findsOneWidget);
          await tester.pumpAndSettle();
        }
      });
    }
  });

  group('a switch', () {
    const motion = EditorSwitchMotion(
      leaving: EditorSwitchLeg(
        duration: Duration(milliseconds: 100),
        shift: 40,
        opacity: 1,
      ),
      arriving: EditorSwitchLeg(
        duration: Duration(milliseconds: 200),
        shift: -20,
        scale: 0.5,
      ),
    );
    final pressed = <String>[];
    setUp(pressed.clear);

    Future<void> show(WidgetTester tester, String id, {bool isStill = false}) =>
        tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(disableAnimations: isStill),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Center(
                child: EditorSwitch(
                  id: id,
                  motion: motion,
                  child: GestureDetector(
                    onTap: () => pressed.add(id),
                    child: SizedBox.square(
                      dimension: 100,
                      child: ColoredBox(
                        color: const Color(0xFF102030),
                        child: Text(id),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

    List<String> seen(WidgetTester tester) => [
      for (final text in tester.widgetList<Text>(find.byType(Text))) text.data!,
    ];
    double opacity(WidgetTester tester) =>
        tester.widget<Opacity>(find.byType(Opacity)).opacity;

    testWidgets('lets the one go, then the other come', (tester) async {
      await show(tester, 'a');
      final Rect(center: rest) = tester.getRect(find.byType(ColoredBox));
      await show(tester, 'b');
      // An animation is over in the first frame past its end.
      for (final (ms, passed, there, dy, width, shown) in [
        (0, 0, 'a', 0, 100, 1),
        (50, 50, 'a', 20, 100, 1),
        (90, 40, 'a', 36, 100, 1),
        (101, 11, 'b', -20, 50, 0),
        (201, 100, 'b', -10, 75, 0.5),
        (302, 101, 'b', 0, 100, 1),
      ]) {
        await tester.pump(Duration(milliseconds: passed));
        expect(seen(tester), [there], reason: '$ms ms');
        final rect = tester.getRect(find.byType(ColoredBox));
        expect(rect.center.dy - rest.dy, closeTo(dy, 0.01), reason: '$ms ms');
        expect(rect.width, closeTo(width, 0.01), reason: '$ms ms');
        expect(opacity(tester), closeTo(shown, 0.01), reason: '$ms ms');
      }
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('what goes takes no press, what comes does', (tester) async {
      await show(tester, 'a');
      final center = tester.getCenter(find.byType(ColoredBox));
      await show(tester, 'b');
      await tester.pump(const Duration(milliseconds: 20));
      await tester.tapAt(center);
      expect(pressed, isEmpty);
      await tester.pump(const Duration(milliseconds: 81));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tapAt(center);
      expect(pressed, ['b']);
      await tester.pumpAndSettle();
    });

    testWidgets('a burst ends on the last, with one there all the time', (
      tester,
    ) async {
      await show(tester, 'a');
      for (final id in ['b', 'c', 'a', 'b', 'c', 'd', 'c', 'b', 'd']) {
        await show(tester, id);
        await tester.pump(const Duration(milliseconds: 35));
        expect(seen(tester), hasLength(1));
      }
      await tester.pumpAndSettle();
      expect(seen(tester), ['d']);
      expect(opacity(tester), 1);
    });

    testWidgets('turns back to the one still seen, from where it is', (
      tester,
    ) async {
      await show(tester, 'a');
      final Rect(center: rest) = tester.getRect(find.byType(ColoredBox));
      double away() =>
          tester.getRect(find.byType(ColoredBox)).center.dy - rest.dy;
      await show(tester, 'b');
      await tester.pump(const Duration(milliseconds: 50));
      await show(tester, 'a');
      expect(away(), closeTo(20, 0.01));
      // Half of the way back takes half of the time.
      await tester.pump(const Duration(milliseconds: 50));
      expect(away(), closeTo(10, 0.01));
      await tester.pump(const Duration(milliseconds: 51));
      expect(away(), 0);
      expect(seen(tester), ['a']);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('one that leaves while it comes goes back where it came from', (
      tester,
    ) async {
      await show(tester, 'a');
      final Rect(center: rest) = tester.getRect(find.byType(ColoredBox));
      await show(tester, 'b');
      await tester.pump(const Duration(milliseconds: 101));
      await tester.pump(const Duration(milliseconds: 100));
      await show(tester, 'c');
      final Rect(:center) = tester.getRect(find.byType(ColoredBox));
      expect(center.dy - rest.dy, closeTo(-10, 0.01));
      await tester.pump(const Duration(milliseconds: 25));
      expect(
        tester.getRect(find.byType(ColoredBox)).center.dy - rest.dy,
        closeTo(-15, 0.01),
      );
      await tester.pumpAndSettle();
      expect(seen(tester), ['c']);
    });

    testWidgets('is at once for who asked for less motion', (tester) async {
      await show(tester, 'a', isStill: true);
      await show(tester, 'b', isStill: true);
      expect(seen(tester), ['b']);
      expect(opacity(tester), 1);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });
}

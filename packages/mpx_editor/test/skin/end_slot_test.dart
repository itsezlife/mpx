/// A button of the host's beside the one that finishes the edit: where each
/// form of the preset look has it, and when.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../shell/surface_driver.dart';
import 'skin_driver.dart';
import 'skin_finders.dart';

const _own = Key('own');

final class _Host {
  bool isThere = true;
  int presses = 0;

  EditorSkin skinOf(EditorLook look) => EditorSkin(
    look,
    EditorEndSlot(
      (context, surface) => !isThere
          ? null
          : look.formOf(surface) == EditorForm.window
          ? EditorWindowGlyph(
              key: _own,
              glyph: look.glyphs.done,
              label: 'Own',
              look: look,
              onPressed: () => presses++,
            )
          : SizedBox(
              key: _own,
              width: 52,
              height: 44,
              child: EditorPress(
                label: 'Own',
                onPressed: () => presses++,
                child: const SizedBox.expand(),
              ),
            ),
    ),
  );
}

void main() {
  const labels = EditorLabels();
  final own = find.byKey(_own).hitTestable();

  Rect pressOf(WidgetTester tester, String label) =>
      tester.getRect(findPress(label).hitTestable());

  Future<SurfaceDriver> open(
    WidgetTester tester,
    EditorSkin skin, {
    double width = 390,
    TextDirection direction = TextDirection.ltr,
    double text = 1,
    EditSlots slots = const EditSlots(),
  }) => tester.openSkin(
    width: width,
    skin: skin,
    direction: direction,
    text: text,
    slots: slots,
    platform: skin.look.form == EditorForm.window
        ? EditPlatform.macOS
        : EditPlatform.android,
    policy: skin.look.form == EditorForm.window
        ? (_) => EditPolicy.$Desktop
        : null,
  );

  final forms = [
    (name: 'phone', look: const EditorLook(), width: 390.0),
    (name: 'column', look: const EditorLook(), width: 1200.0),
    (name: 'window, narrow', look: EditorLook.$Desktop, width: 420.0),
    (name: 'window, wide', look: EditorLook.$Desktop, width: 1200.0),
  ];
  for (final (:name, :look, :width) in forms) {
    testWidgets('$name: at rest only, one tap each, and none of its room is '
        'kept without a button', (tester) async {
      final host = _Host()..isThere = false;
      await open(tester, EditorSkin(look), width: width);
      final plain = pressOf(tester, labels.done);
      final driver = await open(tester, host.skinOf(look), width: width);
      expect(own, findsNothing);
      expect(pressOf(tester, labels.done), plain);

      host.isThere = true;
      final again = await open(tester, host.skinOf(look), width: width);
      expect(own, findsOneWidget);
      await tester.tap(own);
      expect(host.presses, 1);
      await tester.goInto(again, EditTool.brush);
      expect(own, findsNothing);
      again.surface.cancel();
      await tester.pumpAndSettle();
      expect(own, findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(driver.surface.isOver, isFalse);
    });
  }

  for (final direction in TextDirection.values) {
    testWidgets('on a phone it is outside of the finishing button, '
        '${direction.name}', (tester) async {
      await open(
        tester,
        _Host().skinOf(const EditorLook()),
        direction: direction,
      );
      final done = pressOf(tester, labels.done);
      final button = tester.getRect(own);
      expect(button.center.dy, done.center.dy);
      if (direction == TextDirection.ltr) {
        expect((button.left - done.right, 390 - button.right), (8, 8));
      } else {
        expect((done.left - button.right, button.left), (8, 8));
      }
    });

    testWidgets('in a column it is outside of the finishing button, '
        '${direction.name}', (tester) async {
      await open(
        tester,
        _Host().skinOf(const EditorLook()),
        width: 1200,
        direction: direction,
      );
      final done = pressOf(tester, labels.done);
      final button = tester.getRect(own);
      expect(button.center.dy, done.center.dy);
      expect(
        direction == TextDirection.ltr
            ? button.left - done.right
            : done.left - button.right,
        const EditorColumnTokens().edge,
      );
    });

    for (final width in [420.0, 1200.0]) {
      testWidgets('in a window of $width it is on the bar, before the word '
          'that finishes, and the bar stays as wide, ${direction.name}', (
        tester,
      ) async {
        await open(
          tester,
          _Host().skinOf(EditorLook.$Desktop),
          width: width,
          direction: direction,
          text: 2,
        );
        final plate = tester.getRect(
          find.ancestor(of: own, matching: find.byType(EditorWindowPlate)),
        );
        expect(plate.width, width < 422 ? width - 4 : 418);
        final button = tester.getRect(own);
        expect(plate.contains(button.topLeft), isTrue);
        expect(plate.contains(button.bottomRight - const Offset(1, 1)), isTrue);
        final order = [
          pressOf(tester, labels.cancel).center.dx,
          pressOf(tester, labels.ratios).center.dx,
          button.center.dx,
          pressOf(tester, labels.done).center.dx,
        ];
        expect(
          direction == TextDirection.ltr ? order : order.reversed.toList(),
          [...order]..sort(),
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('a host whose own bars finish the edit still has it', (
    tester,
  ) async {
    for (final (:name, :look, :width) in forms) {
      if (name == 'column') continue;
      await open(
        tester,
        _Host().skinOf(look),
        width: width,
        slots: const EditSlots(hasOwnEnd: true),
      );
      expect(own, findsOneWidget, reason: name);
      expect(findPress(labels.done).hitTestable(), findsNothing);
    }
  });
}

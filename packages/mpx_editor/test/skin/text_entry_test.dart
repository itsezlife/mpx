import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import '../shell/surface_driver.dart';
import 'skin_driver.dart';
import 'skin_finders.dart';

const _draw = EditorDrawLabels();
const _labels = EditorLabels();

/// How long the last taps of a burst do nothing.
const _burst = Duration(milliseconds: 401);

extension on WidgetTester {
  Future<SurfaceDriver> openText({
    EditSlots slots = const EditSlots(),
    bool isStill = false,
  }) async {
    if (isStill) {
      platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(platformDispatcher.clearAccessibilityFeaturesTestValue);
    }
    final driver = await openSkin(slots: slots);
    await goInto(driver, EditTool.brush);
    driver.session.addShape();
    await pumpAndSettle();
    return driver;
  }

  void keyboard(double height) =>
      view.viewInsets = FakeViewPadding(bottom: height);

  Future<void> type(SurfaceDriver driver) async {
    EditorDrawActions(driver.surface).addText();
    keyboard(300);
    await pumpAndSettle();
    testTextInput.enterText('ab');
    await pump();
  }

  bool isThere(String label) =>
      findPress(label).hitTestable().evaluate().isNotEmpty;

  double opacityOf(Finder of) => widgetList<Opacity>(
    find.ancestor(of: of, matching: find.byType(Opacity)),
  ).fold(1, (all, one) => all * one.opacity);
}

EntitiesController _entities(SurfaceDriver driver) =>
    driver.session.session.entities;

bool _isTyping(SurfaceDriver driver) =>
    _entities(driver).value.phase is EntitiesPhase$Editing;

String? _says(SurfaceDriver driver) =>
    switch (_entities(driver).value.part?.entities) {
      [final EditEntity$Text text] => text.text,
      _ => null,
    };

void main() {
  testWidgets('the bar stays, goes under the keyboard and fades with it; the '
      'text\'s controls stand on the higher of the two', (tester) async {
    final driver = await tester.openText();
    EditorDrawActions(driver.surface).addText();
    await tester.pumpAndSettle();
    final cancel = findPress(_labels.cancel);
    final bar = tester.getRect(cancel);
    final row = tester.getRect(findPress(_draw.addText)).bottom;
    final under = 780 - row;
    for (final height in [0, 12, 24, 36, 48, 60, 180, 300, 180, 48, 24, 0]) {
      tester.keyboard(height.toDouble());
      // One frame: it is the keyboard's own way, not one of ours after it.
      await tester.pump();
      expect(tester.getRect(cancel), bar, reason: '$height');
      expect(
        tester.opacityOf(cancel),
        moreOrLessEquals((1 - height / 48).clamp(0, 1), epsilon: 0.001),
        reason: '$height',
      );
      expect(
        tester.getRect(findPress(_draw.addText)).bottom,
        row - (height > 48 ? height - 48 : 0),
        reason: '$height of $under',
      );
    }
    await tester.pumpAndSettle();
    expect(tester.isThere(_labels.cancel), isTrue);
  });

  testWidgets('the picture has the same room at the top all the way', (
    tester,
  ) async {
    final driver = await tester.openText();
    EditorDrawActions(driver.surface).addText();
    await tester.pumpAndSettle();
    double top() => driver.surface.canvas!.view.value!.area.top;
    final before = top();
    for (final height in [1.0, 30.0, 300.0]) {
      tester.keyboard(height);
      await tester.pump();
      expect(top(), before);
    }
  });

  testWidgets('undo and the rest at the top make way for Clear and Done, and '
      'never lie over them', (tester) async {
    final driver = await tester.openText();
    final undo = findPress(_labels.undo);
    final clear = findPress(_draw.clearText);
    expect(undo, findsOneWidget);
    expect(clear, findsNothing);
    EditorDrawActions(driver.surface).addText();
    await tester.pump();
    for (final (height, to, from) in [
      (300.0, clear, undo),
      (0.0, undo, clear),
    ]) {
      tester.keyboard(height);
      await tester.pump();
      for (var time = 0; time < 400; time += 10) {
        expect(undo.evaluate().length + clear.evaluate().length, 1);
        await tester.pump(const Duration(milliseconds: 10));
      }
      await tester.pumpAndSettle();
      expect(to.hitTestable(), findsOneWidget);
      expect(from, findsNothing);
      // The keyboard went by itself: the text is typed still.
      expect(_isTyping(driver), isTrue);
    }
    expect(tester.getRect(undo).left, lessThan(60));
  });

  testWidgets('Clear is at the start and Done at the end, from right to left '
      'too', (tester) async {
    final driver = await tester.openSkin(direction: TextDirection.rtl);
    await tester.goInto(driver, EditTool.text);
    await tester.type(driver);
    final clear = tester.getRect(findPress(_draw.clearText).hitTestable());
    final done = tester.getRect(findPress(_labels.done).hitTestable());
    expect(clear.right, greaterThan(370));
    expect(done.left, lessThan(20));
  });

  group('what ends it', () {
    for (final (name, end, says, isTyping)
        in <
          (
            String,
            Future<void> Function(WidgetTester, SurfaceDriver),
            String?,
            bool,
          )
        >[
          (
            'Done',
            (t, _) => t.tap(findPress(_labels.done).hitTestable()),
            'ab',
            false,
          ),
          ('Clear', (t, _) => t.tap(findPress(_draw.clearText)), null, false),
          ('beside it', (t, _) => t.tapAt(const Offset(200, 70)), 'ab', false),
          (
            'the system closes the keyboard',
            (t, _) async => t.keyboard(0),
            'ab',
            true,
          ),
          (
            'back, which the system gives only once its keyboard is gone',
            (t, driver) async {
              t.keyboard(0);
              await t.pumpAndSettle();
              driver.surface.back();
            },
            'ab',
            false,
          ),
          (
            'turned on its side',
            (t, _) async {
              t.view.physicalSize = const Size(780, 390);
              t.keyboard(180);
            },
            'ab',
            true,
          ),
        ]) {
      for (final hasPanel in [false, true]) {
        testWidgets('$name${hasPanel ? ', with the emoji there' : ''}', (
          tester,
        ) async {
          final panel = FakeEditTextPanel(height: 180);
          addTearDown(panel.dispose);
          final driver = await tester.openText(
            slots: EditSlots(textPanel: panel),
          );
          await tester.type(driver);
          if (hasPanel) {
            await tester.tap(findPress(_draw.emoji));
            tester.keyboard(0);
            await tester.pumpAndSettle();
            // They have the keyboard's place: nothing is back for that.
            expect(tester.isThere(_draw.clearText), isTrue);
            expect(tester.isThere(_labels.cancel), isFalse);
          }
          await end(tester, driver);
          if (!isTyping) tester.keyboard(0);
          await tester.pumpAndSettle();
          // Back closes the emoji first.
          if (hasPanel && name.startsWith('back')) {
            expect(_isTyping(driver), isTrue);
            expect(panel.isOpen.value, isFalse);
            driver.surface.back();
            await tester.pumpAndSettle();
          }
          expect(_isTyping(driver), isTyping);
          expect(_says(driver), says);
          expect(driver.surface.value.mode, EditMode.draw);
          if (!isTyping) {
            expect(panel.isOpen.value, isFalse);
            expect(tester.testTextInput.isVisible, isFalse);
            expect(tester.isThere(_labels.cancel), isTrue);
            expect(tester.isThere(_labels.undo), isTrue);
          }
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  testWidgets('on iOS the button is Cancel and drops what was typed', (
    tester,
  ) async {
    final driver = await tester.openSkin(
      platform: EditPlatform.iOS,
      policy: (preset) =>
          EditPolicy.$IOS.copyWith(environment: preset.environment),
    );
    await tester.goInto(driver, EditTool.text);
    final entities = driver.session.session.entities;
    await tester.type(driver);
    expect(findPress(_draw.clearText), findsNothing);
    await tester.tap(findPress(_labels.cancel).hitTestable());
    await tester.pump();
    // A new one goes; one that was there says what it did (the table).
    expect(entities.value.part, isNull);
    expect(entities.value.phase, isA<EntitiesPhase$Idle>());
  });

  group('a burst of taps is one', () {
    for (final isStill in [false, true]) {
      for (final (label, says) in [
        (_labels.done, 'ab'),
        (_draw.clearText, null),
      ]) {
        testWidgets('on $label${isStill ? ', without motion' : ''}', (
          tester,
        ) async {
          final driver = await tester.openText(isStill: isStill);
          await tester.type(driver);
          final place = tester.getCenter(findPress(label).hitTestable());
          for (var i = 0; i < 6; i++) {
            await tester.tapAt(place);
            tester.keyboard(0);
            await tester.pump(const Duration(milliseconds: 60));
          }
          await tester.pumpAndSettle();
          expect(_isTyping(driver), isFalse);
          expect(_says(driver), says);
          // Neither undone nor the drawing cleared, which lie there then.
          expect(driver.session.items, 1);
          await tester.pump(_burst);
          await tester.tap(findPress(_labels.undo));
          await tester.pumpAndSettle();
          expect(_says(driver), isNull);
        });
      }
    }
  });

  testWidgets('with a keyboard of its own on the desk nothing changes', (
    tester,
  ) async {
    final driver = await tester.openText();
    EditorDrawActions(driver.surface).addText();
    await tester.pumpAndSettle();
    expect(tester.isThere(_labels.cancel), isTrue);
    expect(findPress(_draw.clearText), findsNothing);
  });
}

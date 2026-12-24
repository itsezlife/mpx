import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/src/render/canvas/entity_text_picture.dart';
import 'package:mpx_editor/testing.dart';

import '../shell/surface_driver.dart';
import 'skin_driver.dart';
import 'skin_finders.dart';

void main() {
  const labels = EditorDrawLabels();

  Future<(SurfaceDriver, FakeEditTextPanel)> open(
    WidgetTester tester, {
    double width = 390,
  }) async {
    final panel = FakeEditTextPanel();
    addTearDown(panel.dispose);
    final driver = await tester.openSkin(
      width: width,
      slots: EditSlots(textPanel: panel),
    );
    await tester.goInto(driver, EditTool.text);
    return (driver, panel);
  }

  void keyboard(WidgetTester tester, double height) =>
      tester.view.viewInsets = FakeViewPadding(bottom: height);

  double controlsAt(WidgetTester tester) =>
      tester.getRect(findPress(labels.addText)).bottom;

  EntitiesController entitiesOf(SurfaceDriver driver) =>
      driver.session.session.entities;

  testWidgets('there is no button without the host\'s panel', (tester) async {
    final driver = await tester.openSkin();
    await tester.goInto(driver, EditTool.text);
    expect(findPress(labels.emoji), findsNothing);
    expect(findPress(labels.addText), findsOneWidget);
  });

  testWidgets('from the keyboard to the panel and back nothing jumps', (
    tester,
  ) async {
    final (driver, panel) = await open(tester);
    entitiesOf(driver).addText();
    keyboard(tester, 300);
    await tester.pumpAndSettle();
    final place = controlsAt(tester);
    expect(place, lessThan(480));

    await tester.tap(findPress(labels.emoji));
    // The keyboard goes, a part each frame.
    for (final height in [300.0, 200.0, 80.0, 0.0]) {
      keyboard(tester, height);
      await tester.pump(const Duration(milliseconds: 60));
      expect(controlsAt(tester), place, reason: '$height');
    }
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(findPress(labels.emoji), findsNothing);

    await tester.tap(findPress(labels.keyboard));
    for (final height in [0.0, 120.0, 300.0]) {
      keyboard(tester, height);
      await tester.pump(const Duration(milliseconds: 60));
      expect(controlsAt(tester), place, reason: '$height');
    }
    expect(tester.testTextInput.isVisible, isTrue);
    panel.keyboardIsUp();
    await tester.pumpAndSettle();
    expect(controlsAt(tester), place);
  });

  testWidgets('its emoji go into the text, at the caret, one after another', (
    tester,
  ) async {
    final (driver, _) = await open(tester);
    await tester.tap(findPress(labels.emoji));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    for (var i = 0; i < 3; i++) {
      await tester.tapAt(const Offset(195, 700));
    }
    await tester.pumpAndSettle();
    final text = entitiesOf(driver).selected! as EditEntity$Text;
    expect(text.pictures, hasLength(3));
    expect(entitiesOf(driver).value.phase, isA<EntitiesPhase$Editing>());
    expect(find.byType(EntityTextPicture), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('its button types a new text, or the selected one; a burst of '
      'taps leaves one text', (tester) async {
    final (driver, panel) = await open(tester);
    final entities = entitiesOf(driver);
    final center = tester.getCenter(findPress(labels.emoji).hitTestable());
    for (var i = 0; i < 3; i++) {
      await tester.tapAt(center);
    }
    await tester.pumpAndSettle();
    expect(panel.isOpen.value, isTrue);
    entities
      ..editText('ab')
      ..commitEdit();
    await tester.pumpAndSettle();
    expect(panel.isOpen.value, isFalse);
    expect(entities.value.part!.entities, hasLength(1));

    entities.select(entities.value.part!.entities.single.id);
    await tester.pumpAndSettle();
    await tester.tap(findPress(labels.emoji));
    await tester.pumpAndSettle();
    expect(entities.value.phase, isA<EntitiesPhase$Editing>());
    expect(entities.value.part!.entities, hasLength(1));
    expect(panel.isOpen.value, isTrue);
  });

  testWidgets('Escape closes the panel, and then the edit', (tester) async {
    final (driver, panel) = await open(tester);
    await tester.tap(findPress(labels.emoji));
    await tester.pumpAndSettle();
    entitiesOf(driver).editText('ab');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(panel.isOpen.value, isFalse);
    expect(entitiesOf(driver).value.phase, isA<EntitiesPhase$Editing>());
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(entitiesOf(driver).value.phase, isNot(isA<EntitiesPhase$Editing>()));
  });

  testWidgets('beside a column the same button says where it is', (
    tester,
  ) async {
    final (_, panel) = await open(tester, width: 1200);
    final button = find.byWidgetPredicate(
      (widget) => widget is EditorPress && widget.label == labels.emoji,
    );
    final place = tester.getRect(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(panel.isOpen.value, isTrue);
    expect(panel.anchor!.center, within(distance: 2.0, from: place.center));
  });

  for (final width in [320.0, 390.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('all fits at $width, text $scale', (tester) async {
        final panel = FakeEditTextPanel();
        addTearDown(panel.dispose);
        final driver = await tester.openSkin(
          width: width,
          text: scale,
          slots: EditSlots(textPanel: panel),
        );
        await tester.goInto(driver, EditTool.text);
        expect(tester.takeException(), isNull);
        expect(findPress(labels.emoji).hitTestable(), findsOneWidget);
      });
    }
  }
}

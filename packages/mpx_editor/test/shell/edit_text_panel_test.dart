import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import 'surface_driver.dart';

void main() {
  Future<(SurfaceDriver, FakeEditTextPanel)> typing({
    Future<EntityPick?> Function(EditContentRequest)? pickEntity,
  }) async {
    final panel = FakeEditTextPanel();
    addTearDown(panel.dispose);
    final driver = await SurfaceDriver.open(
      slots: EditSlots(textPanel: panel, pickEntity: pickEntity),
    );
    driver
      ..goInto(EditTool.text)
      ..session.session.entities.addText();
    return (driver, panel);
  }

  test('there is none without the host\'s, and none without a text', () async {
    final none = await SurfaceDriver.open();
    none
      ..goInto(EditTool.text)
      ..session.session.entities.addText();
    expect(none.surface.toggleTextPanel(), isFalse);
    expect(none.surface.closeTextPanel(), isFalse);

    final (driver, panel) = await typing();
    driver.session.session.entities.commitEdit();
    expect(driver.surface.toggleTextPanel(), isFalse);
    expect(panel.calls, isEmpty);
  });

  test('it takes the keyboard\'s place and gives it back', () async {
    final (driver, panel) = await typing();
    final keyboard = driver.session.session.entities.wantsKeyboard;
    const button = Rect.fromLTWH(1, 2, 3, 4);
    expect(driver.surface.toggleTextPanel(anchor: button), isTrue);
    expect((keyboard.value, panel.isOpen.value), (false, true));
    expect(panel.anchor, button);
    expect(driver.surface.toggleTextPanel(), isTrue);
    expect((keyboard.value, panel.isOpen.value), (true, false));
    expect(panel.calls, ['open', 'to keyboard']);
  });

  test('a burst ends as its last tap says', () async {
    final (driver, panel) = await typing();
    for (var i = 0; i < 5; i++) {
      driver.surface.toggleTextPanel();
    }
    expect(panel.isOpen.value, isTrue);
    expect(driver.session.session.entities.wantsKeyboard.value, isFalse);
    expect(panel.calls, ['open', 'to keyboard', 'open', 'to keyboard', 'open']);
  });

  for (final (name, act, call) in [
    (
      'a tap on the text brings the keyboard',
      (SurfaceDriver driver) => driver.session.session.entities.showKeyboard(),
      'to keyboard',
    ),
    (
      'the end of the edit',
      (SurfaceDriver driver) => driver.session.session.entities.commitEdit(),
      'close',
    ),
    (
      'an edit that is dropped',
      (SurfaceDriver driver) => driver.session.session.entities.cancelEdit(),
      'close',
    ),
    (
      'a popup of its own',
      (SurfaceDriver driver) => driver.surface.popups
          .show<Object>((_, _) => const SizedBox())
          .ignore(),
      'close',
    ),
    (
      'the host\'s sheet of stickers',
      (SurfaceDriver driver) => driver.surface
          .pickEntity(_NoContext(), EditContentKind.sticker)
          .ignore(),
      'close',
    ),
    (
      'the end of the surface',
      (SurfaceDriver driver) => driver.surface.dispose(),
      'close',
    ),
  ]) {
    test('closes it: $name', () async {
      final (driver, panel) = await typing(pickEntity: (_) async => null);
      driver.surface.toggleTextPanel();
      act(driver);
      expect(panel.isOpen.value, isFalse);
      expect(panel.calls, ['open', call]);
    });
  }

  test('a popup that goes on with typing leaves it', () async {
    final (driver, panel) = await typing();
    driver.surface.toggleTextPanel();
    driver.surface.popups
        .show<Object>((_, _) => const SizedBox(), keepsKeyboard: true)
        .ignore();
    expect(panel.isOpen.value, isTrue);
  });

  test('back closes it first, without the keyboard, and the edit goes on; it '
      'can be opened again', () async {
    final (driver, panel) = await typing();
    final entities = driver.session.session.entities..editText('ab');
    driver.surface.toggleTextPanel();
    expect(driver.surface.back(), isTrue);
    expect(panel.calls, ['open', 'close']);
    expect(entities.wantsKeyboard.value, isFalse);
    expect(entities.value.phase, isA<EntitiesPhase$Editing>());
    expect(driver.surface.toggleTextPanel(), isTrue);
    expect(panel.isOpen.value, isTrue);
    expect(driver.surface.back(), isTrue);
    expect(driver.surface.back(), isTrue);
    expect(entities.value.phase, isNot(isA<EntitiesPhase$Editing>()));
  });
}

final class _NoContext extends Fake implements BuildContext {}

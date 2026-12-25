import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'session_driver.dart';

void main() {
  test('one history over all tools: undone and redone one by one, and every '
      'tool shows what the recipe says', () async {
    final driver = await SessionDriver.open();
    final session = driver.session;
    final seen = [driver.recipe];
    void step(void Function() act) {
      act();
      seen.add(driver.recipe);
    }

    step(session.crop.turn);
    step(() => session.adjust.setValue(AdjustTool.exposure, 0.3));
    step(driver.addShape);
    step(driver.addSticker);
    step(session.crop.mirror);
    expect(seen.toSet(), hasLength(6));

    void expectAt(int index) {
      final recipe = seen[index];
      expect(driver.recipe, recipe);
      expect(session.preview!.recipe, recipe);
      expect(session.crop.value.geometry, recipe.geometry);
      expect(session.adjust.value.part, recipe.adjust);
      expect(session.paint.value.paint, recipe.paint);
      expect(session.entities.value.part, recipe.entities);
    }

    for (var index = 4; index >= 0; index--) {
      expect(session.undo(), isTrue);
      expectAt(index);
    }
    expect(session.undo(), isFalse);
    expect(driver.editing.hasChanges, isFalse);
    for (var index = 1; index <= 5; index++) {
      expect(session.redo(), isTrue);
      expectAt(index);
    }
    expect(session.redo(), isFalse);
  });

  test('a new step after an undo ends the redo', () async {
    final driver = await SessionDriver.open();
    driver
      ..addShape()
      ..addShape();
    driver.session.undo();
    expect(driver.editing.canRedo, isTrue);

    driver.session.crop.turn();

    expect(driver.editing.canRedo, isFalse);
    expect(driver.session.redo(), isFalse);
    expect(driver.items, 1);
  });

  test('a drag is one step however many moves it had, and the recipe follows '
      'each', () async {
    final driver = await SessionDriver.open();
    final adjust = driver.session.adjust;
    const slider = AdjustSlider.tool(AdjustTool.exposure);
    const track = AdjustTrack(start: 100, end: 300, thumb: 20);
    final seen = <EditRecipe>{};
    driver.session.recipe.addListener(() => seen.add(driver.recipe));

    adjust.sliderDown(1, slider, adjust.thumbOf(slider, track), track: track);
    for (var x = 210.0; x <= 290; x += 10) {
      adjust.pointerMove(1, x);
      expect(driver.recipe.adjust, adjust.value.part);
    }
    expect(driver.editing.canUndo, isFalse);
    adjust.pointerUp(1);

    expect(seen.length, greaterThan(5));
    expect(driver.session.undo(), isTrue);
    expect(driver.recipe.isEmpty, isTrue);
    expect(driver.session.undo(), isFalse);
  });

  test('clear all and the reset of a tool are steps like others', () async {
    final driver = await SessionDriver.open();
    driver
      ..addShape()
      ..addShape();
    driver.session.paint.clear();
    expect(driver.items, 0);
    driver.session.undo();
    expect(driver.items, 2);

    driver.session.adjust
      ..setValue(AdjustTool.fade, 0.5)
      ..setValue(AdjustTool.grain, 0.5);
    final before = driver.recipe;
    driver.session.adjust.reset();
    driver.session.undo();
    expect(driver.recipe, before);
  });

  test(
    'a cancelled tool leaves nothing of itself, not in the redo either',
    () async {
      final driver = await SessionDriver.open();
      driver.addShape();
      final before = driver.recipe;
      driver.session.enter(EditTool.turn);
      driver.session.crop
        ..turn()
        ..turn()
        ..mirror();
      driver.session.undo();

      driver.session.cancelTool();

      expect(driver.recipe, before);
      expect(driver.session.crop.value.geometry, isNull);
      expect(driver.editing.canRedo, isFalse);
      expect(driver.session.undo(), isTrue);
      expect(driver.items, 0);
    },
  );

  test('a cancel goes back to the mark also when undo went past it and on '
      'another way', () async {
    final driver = await SessionDriver.open(platform: EditPlatform.web);
    driver
      ..addShape()
      ..addShape();
    final mark = driver.recipe;
    driver.session.enter(EditTool.adjust);
    driver.session
      ..undo()
      ..undo();
    driver.session.adjust.setValue(AdjustTool.contrast, 0.5);
    expect(driver.items, 0);

    driver.session.cancelTool();

    expect(driver.recipe, mark);
    driver.session.undo();
    expect(driver.items, 1);
  });

  test('a tool left as it was leaves the redo as it was', () async {
    final driver = await SessionDriver.open();
    driver
      ..addShape()
      ..addShape();
    driver.session.undo();

    driver.session.enter(EditTool.shapes);
    // It was not made in here.
    expect(driver.editing.canRedo, isFalse);
    driver.session.cancelTool();

    expect(driver.editing.canRedo, isTrue);
    driver.session.redo();
    expect(driver.items, 2);
  });

  test(
    'an accepted tool leaves its steps in the history, one by one',
    () async {
      final driver = await SessionDriver.open();
      driver.session.enter(EditTool.shapes);
      driver
        ..addShape()
        ..addShape();
      driver.session.acceptTool();

      expect(driver.editing.tool, isNull);
      driver.session.undo();
      expect(driver.items, 1);
      driver.session.undo();
      expect(driver.items, 0);
    },
  );

  test(
    'tools of one mode share a mark; a burst of taps on one is one visit',
    () async {
      final driver = await SessionDriver.open();
      driver.session.enter(EditTool.brush);
      driver.addShape();
      driver.session
        ..enter(EditTool.stickers)
        ..enter(EditTool.stickers)
        ..enter(EditTool.stickers);
      driver.addSticker();
      expect(driver.editing.tool, EditTool.stickers);
      expect(driver.session.canvasTool, driver.session.entities);

      driver.session.cancelTool();

      expect(driver.recipe.isEmpty, isTrue);
    },
  );

  test(
    'a tool the brief does not have is not entered, nor is the quality',
    () async {
      final driver = await SessionDriver.open(
        brief: const EditBrief(tools: {EditTool.frame, EditTool.quality}),
      );

      expect(driver.session.enter(EditTool.adjust), isFalse);
      expect(driver.session.enter(EditTool.quality), isFalse);
      expect(driver.session.enter(EditTool.frame), isTrue);
      expect(driver.session.canvasTool, driver.session.crop);
    },
  );

  test('the history keeps as many steps as the policy says; a cancel still '
      'goes back to a mark it forgot', () async {
    final driver = await SessionDriver.open(historyDepth: 3);
    driver.addShape();
    driver.session.enter(EditTool.shapes);
    for (var i = 0; i < 5; i++) {
      driver.addShape();
    }
    expect(driver.items, 6);

    var undone = 0;
    while (driver.session.undo()) {
      undone++;
    }
    expect(undone, 3);
    expect(driver.items, 3);

    driver.session.cancelTool();
    expect(driver.items, 1);
    expect(driver.session.undo(), isTrue);
    expect(driver.items, 0);
  });

  test('while a text is typed undo is the field\'s; leaving the tool keeps '
      'what was typed', () async {
    final driver = await SessionDriver.open();
    driver.session.enter(EditTool.text);
    driver.session.entities
      ..addText()
      ..editText('Hi');
    expect(driver.editing.canUndo, isFalse);
    expect(driver.session.undo(), isFalse);
    // The field shows it, so the picture under it does not.
    expect(driver.recipe.entities, isNotNull);
    expect(driver.session.preview!.recipe.entities, isNull);

    driver.session.acceptTool();

    expect(driver.session.entities.value.phase, isA<EntitiesPhase$Idle>());
    expect(driver.session.entities.value.selected, isNull);
    expect(driver.session.preview!.recipe.entities, isNotNull);
    expect(driver.session.undo(), isTrue);
    expect(driver.recipe.entities, isNull);
  });

  test(
    'comparing shows the picture before its colours and changes no recipe',
    () async {
      final driver = await SessionDriver.open();
      driver.session.enter(EditTool.adjust);
      driver.session.adjust.setValue(AdjustTool.exposure, 0.5);
      final recipe = driver.recipe;

      driver.session.adjust.pictureDown(1);
      expect(driver.session.preview!.recipe.adjust, isNull);
      expect(driver.recipe, recipe);
      expect(driver.session.done(), isFalse);

      driver.session.adjust.pointerUp(1);
      expect(driver.session.preview!.recipe, recipe);
    },
  );

  test('a session that opens an edited item has nothing to undo; what is '
      'painted can still be cleared', () async {
    final first = await SessionDriver.open();
    first
      ..addShape()
      ..addShape();
    final result = (await first.finish())!;

    final again = await SessionDriver.open(saved: result.encoded);
    expect(again.items, 2);
    expect(again.editing.canUndo, isFalse);
    expect(again.editing.hasChanges, isFalse);
    again.session.paint.clear();
    expect(again.recipe.isEmpty, isTrue);
    expect(again.editing.hasChanges, isTrue);
  });
}

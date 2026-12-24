import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'session_driver.dart';

/// Where a session is when a trigger comes. One shape was painted before in
/// all of them that got as far, and one more inside the tool.
enum _At {
  loading,
  idle,
  inTool,
  gesture,
  settle,
  picking,
  finishing,
  closed,
  failed,
}

enum _On { enter, accept, cancel, undo, redo, done, cancelDone, discard }

Future<SessionDriver> _bring(_At at) async {
  if (at == _At.loading) return SessionDriver();
  if (at == _At.failed) {
    final driver = SessionDriver(
      item: const EditItem.photo(EditSource.file('/nowhere/at/all.jpg')),
    );
    await driver.session.loaded;
    return driver;
  }
  final driver = await SessionDriver.open();
  driver.addShape();
  switch (at) {
    case _At.loading || _At.failed || _At.idle:
      break;
    case _At.inTool:
      driver.session.enter(EditTool.shapes);
      driver.addShape();
    case _At.gesture:
      driver.session.enter(EditTool.brush);
      driver
        ..addShape()
        ..holdStroke();
    case _At.settle:
      driver.session.enter(EditTool.turn);
      driver.startTurn();
    case _At.picking:
      driver.session.enter(EditTool.stickers);
      driver.addShape();
      driver.session.entities
          .pick(() => Future.delayed(const Duration(milliseconds: 20)))
          .ignore();
    case _At.finishing:
      driver.pixels.hold = true;
      driver.session.done();
    case _At.closed:
      driver.session.discard();
  }
  return driver;
}

/// Pulls the trigger; returns whether the session took it.
bool _pull(SessionDriver driver, _On on) {
  final session = driver.session;
  return switch (on) {
    _On.enter => session.enter(EditTool.adjust),
    _On.accept => session.acceptTool(),
    _On.cancel => session.cancelTool(),
    _On.undo => session.undo(),
    _On.redo => session.redo(),
    _On.done => session.done(),
    _On.cancelDone => session.cancelDone(),
    _On.discard => session.discard(),
  };
}

/// The state as the table writes it: the tool, and what the recipe holds.
String _read(SessionDriver driver) => switch (driver.session.value) {
  EditSessionState$Loading() => 'loading',
  EditSessionState$Editing(:final tool) =>
    '${tool?.name ?? 'idle'} ${driver.items}'
        '${driver.recipe.geometry == null ? '' : ' turned'}',
  EditSessionState$Finishing() => 'finishing',
  EditSessionState$Closed(:final result) =>
    result == null ? 'closed' : 'closed with a result',
  EditSessionState$Failed() => 'failed',
};

void main() {
  // The states of the decision by the triggers. '-' is a trigger dropped: the
  // session says so and nothing changes.
  const table = <_At, List<String>>{
    //             enter       accept    cancel    undo        redo done         cancelDone discard
    _At.loading: ['-', '-', '-', '-', '-', '-', '-', 'closed'],
    _At.idle: ['adjust 1', '-', '-', 'idle 0', '-', 'finishing', '-', 'closed'],
    _At.inTool: [
      'adjust 2',
      'idle 2',
      'idle 1',
      'shapes 1',
      '-',
      'finishing',
      '-',
      'closed',
    ],
    _At.gesture: ['-', '-', 'idle 1', '-', '-', '-', '-', 'closed'],
    _At.settle: ['-', '-', 'idle 1', '-', '-', '-', '-', 'closed'],
    _At.picking: ['-', '-', '-', 'stickers 1', '-', '-', '-', 'closed'],
    _At.finishing: ['-', '-', '-', '-', '-', '-', 'idle 1', '-'],
    _At.closed: ['-', '-', '-', '-', '-', '-', '-', '-'],
    _At.failed: ['-', '-', '-', '-', '-', '-', '-', '-'],
  };

  for (final MapEntry(key: at, value: cells) in table.entries) {
    group(at.name, () {
      for (final (index, cell) in cells.indexed) {
        final on = _On.values[index];
        test('${on.name}: $cell', () async {
          final driver = await _bring(at);
          final before = _read(driver);

          final taken = _pull(driver, on);

          expect(taken, cell != '-');
          expect(_read(driver), cell == '-' ? before : cell);
        });
      }
    });
  }

  group(
    'what an engine does while the session does not edit changes nothing',
    () {
      for (final at in [_At.finishing, _At.closed]) {
        test(at.name, () async {
          final driver = await _bring(at);
          final recipe = driver.recipe;

          driver
            ..addShape()
            ..addSticker();
          driver.session.crop.turn();

          expect(driver.recipe, recipe);
          if (at == _At.finishing) {
            driver.session.cancelDone();
            expect(driver.recipe, recipe);
            expect(driver.items, 1);
            expect(driver.session.paint.value.paint, recipe.paint);
            expect(driver.session.entities.value.part, isNull);
            expect(driver.session.crop.value.geometry, isNull);
          }
        });
      }
    },
  );

  group('undo by policy', () {
    // What `n` undos inside the paint leave of: a turn, a shape in an earlier
    // visit, two shapes in this one.
    const inTool = ['3 turned', '2 turned', '1 turned', '1 turned', '1 turned'];
    const rows = {
      EditPlatform.android: inTool,
      EditPlatform.iOS: inTool,
      EditPlatform.macOS: inTool,
      EditPlatform.desktop: inTool,
      EditPlatform.web: ['3 turned', '2 turned', '1 turned', '0 turned', '0'],
    };
    for (final MapEntry(key: platform, value: cells) in rows.entries) {
      test(platform.name, () async {
        final driver = await SessionDriver.open(platform: platform);
        driver.session.enter(EditTool.turn);
        driver.session.crop.turn();
        driver.session.enter(EditTool.shapes);
        driver.addShape();
        driver.session.acceptTool();
        driver.session.enter(EditTool.shapes);
        driver
          ..addShape()
          ..addShape();

        for (final (count, cell) in cells.indexed) {
          if (count > 0) driver.session.undo();
          final turned = driver.recipe.geometry == null ? '' : ' turned';
          expect('${driver.items}$turned', cell, reason: 'after $count undos');
        }
        expect(driver.editing.canUndo, isFalse);
      });
    }
  });

  group('has changes, against how it opened and against the mark', () {
    test('row by row', () async {
      final driver = await SessionDriver.open();
      final session = driver.session;
      (bool, bool) changes() =>
          (driver.editing.hasChanges, driver.editing.hasToolChanges);

      expect(changes(), (false, false));
      session.enter(EditTool.adjust);
      expect(changes(), (false, false));
      session.adjust.setValue(AdjustTool.contrast, 0.4);
      expect(changes(), (true, true));
      session.acceptTool();
      expect(changes(), (true, false));
      session.enter(EditTool.adjust);
      expect(changes(), (true, false));
      // Set back by hand is no change, however many steps it took.
      session.adjust.setValue(AdjustTool.contrast, 0);
      expect(changes(), (false, true));
      session.cancelTool();
      expect(changes(), (true, false));
    });

    test('a gesture in progress counts, and one taken back does not', () async {
      final driver = await SessionDriver.open();
      driver.session.enter(EditTool.brush);
      driver.holdStroke();
      expect(driver.editing.hasToolChanges, isTrue);
      expect(driver.editing.isBusy, isTrue);

      driver.session.paint.pointerCancel(1);
      expect(driver.editing.hasToolChanges, isFalse);
      expect(driver.editing.isBusy, isFalse);
      expect(driver.editing.canUndo, isFalse);
    });
  });
}

import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../render/render_fixtures.dart';
import 'session_driver.dart';

/// A user of the cutout: a subject over the red quarter, 40 x 30.
extension on SessionDriver {
  CutoutController get cutout => session.cutout;

  Future<void> findSubject() async {
    session.enter(EditTool.cutout);
    cutout
      ..viewChanged(SessionDriver.view)
      ..look(
        FakeSubjectSegmenter(
          find: (_) => [FakeSubjectSegmenter.rectangle(0, 0, 40, 30)],
        ),
      );
    await SessionDriver.until(() => cutout.value.canPick);
  }

  CanvasPointer _at(double x, double y) => CanvasPointer(1, ui.Offset(x, y));

  void drag(ui.Offset from, ui.Offset to) => cutout
    ..pointerDown(_at(from.dx, from.dy))
    ..pointerMove(_at(to.dx, to.dy))
    ..pointerUp(_at(to.dx, to.dy));

  Future<void> cut() async {
    cutout
      ..startPick()
      ..pointerDown(_at(20, 15))
      ..pointerUp(_at(20, 15))
      ..advance(const Duration(seconds: 1));
    await SessionDriver.until(() => cutout.value.isReady);
    expect(cutout.value.isCut, isTrue);
  }

  void stroke(MaskMode mode, ui.Offset at) {
    cutout.setBrush(mode);
    drag(at, at + const ui.Offset(6, 0));
    cutout.setBrush(null);
  }
}

const _brief = EditBrief(
  tools: {...SessionDriver.photoTools, EditTool.cutout},
  output: OutputSpec(format: StillFormat.webp, alpha: true),
);

void main() {
  test('undo takes the outline, then the strokes, last to first, and the cut '
      'last; redo brings them back in their order', () async {
    final driver = await SessionDriver.open(brief: _brief);
    await driver.findSubject();
    final seen = <CutoutPart?>[driver.recipe.cutout];
    void note() => seen.add(driver.recipe.cutout);

    await driver.cut();
    note();
    driver.stroke(MaskMode.erase, const ui.Offset(10, 10));
    note();
    driver.stroke(MaskMode.restore, const ui.Offset(60, 40));
    note();
    driver.cutout
      ..setOutline(0.2, isDone: false)
      ..setOutline(0.4, isDone: false)
      ..setOutline(0.6);
    note();
    expect(seen.map((part) => part?.strokes.length), [null, 0, 1, 2, 2]);
    expect(seen.map((part) => part?.outline), [null, 0, 0, 0, 0.6]);

    for (final part in seen.reversed.skip(1)) {
      expect(driver.session.undo(), isTrue);
      expect(driver.recipe.cutout, part);
      expect(driver.cutout.value.part, part);
    }
    expect(driver.session.undo(), isFalse);
    expect(driver.cutout.value.canPick, isTrue);
    for (final part in seen.skip(1)) {
      expect(driver.session.redo(), isTrue);
      expect(driver.recipe.cutout, part);
    }
    expect(driver.session.redo(), isFalse);
  });

  test('a cut after strokes starts the mask over, as one step', () async {
    final driver = await SessionDriver.open(brief: _brief);
    await driver.findSubject();
    driver.stroke(MaskMode.erase, const ui.Offset(10, 10));
    final before = driver.recipe.cutout;

    await driver.cut();
    expect(driver.recipe.cutout!.strokes, isEmpty);

    driver.session.undo();
    expect(driver.recipe.cutout, before);
    driver.session.undo();
    expect(driver.recipe.cutout, isNull);
  });

  test('taking the cut away is a step, the outline goes with it', () async {
    final driver = await SessionDriver.open(brief: _brief);
    await driver.findSubject();
    await driver.cut();
    driver.cutout.toggleOutline();
    final cut = driver.recipe.cutout;

    driver.cutout.removeCut();
    expect(driver.recipe.isEmpty, isTrue);
    driver.session.undo();
    expect(driver.recipe.cutout, cut);
  });

  test('a cancelled tool leaves nothing, a cut under way included', () async {
    final driver = await SessionDriver.open(brief: _brief);
    await driver.findSubject();
    driver.cutout.startPick();
    driver.drag(const ui.Offset(20, 15), const ui.Offset(20, 15));
    expect(driver.editing.isBusy, isTrue);
    expect(driver.session.acceptTool(), isFalse);
    expect(driver.session.done(), isFalse);

    expect(driver.session.cancelTool(), isTrue);
    await SessionDriver.pump();
    await SessionDriver.pump();

    expect(driver.recipe.isEmpty, isTrue);
    expect(driver.cutout.value.phase, isA<CutoutPhase$Idle>());
    expect(driver.editing.hasChanges, isFalse);
  });

  test(
    'a tool that is left puts the brush away and ends the picking',
    () async {
      final driver = await SessionDriver.open(brief: _brief);
      await driver.findSubject();
      driver.cutout.setBrush(MaskMode.erase);
      driver.session.acceptTool();
      expect(driver.cutout.value.brush, isNull);

      driver.session.enter(EditTool.cutout);
      driver.cutout.startPick();
      expect(driver.editing.isBusy, isFalse);
      driver.session.acceptTool();
      expect(driver.cutout.value.phase, isA<CutoutPhase$Idle>());
    },
  );

  test('the outline does not show while the mask is worked, and stays in the '
      'recipe; what was cut away shows while it is restored', () async {
    final driver = await SessionDriver.open(brief: _brief);
    await driver.findSubject();
    await driver.cut();
    driver.cutout.toggleOutline();
    final preview = driver.session.preview! as EditPreview$Photo;
    expect(preview.recipe.cutout!.outline, 0.5);
    expect(preview.ghost, 0);

    driver.cutout.setBrush(MaskMode.erase);
    expect(preview.recipe.cutout!.outline, 0);
    expect(driver.recipe.cutout!.outline, 0.5);
    expect(preview.ghost, 0);
    driver.cutout.setBrush(MaskMode.restore);
    expect(preview.ghost, greaterThan(0));
    driver.cutout.setBrush(null);
    expect(preview.recipe.cutout!.outline, 0.5);
    expect(preview.ghost, 0);
  });

  test(
    'a reopened edit shows the same cut, and its mask is one file',
    () async {
      final driver = await SessionDriver.open(brief: _brief);
      await driver.findSubject();
      await driver.cut();
      driver
        ..stroke(MaskMode.erase, const ui.Offset(10, 10))
        ..stroke(MaskMode.restore, const ui.Offset(60, 40));
      driver.cutout.toggleOutline();
      driver.session.acceptTool();
      await SessionDriver.until(() => driver.session.preview!.isSettled);
      final shown = await driver.shown();
      expect(shown.letterAt(30, 5), 'R');
      expect(shown.at(78, 5)[3], 0);

      final result = (await driver.finish())!;
      final mask = result.recipe.cutout!.baseMask!;
      expect(result.files, {mask, result.stillFile});
      expect(await driver.files.list(), result.files);

      final again = await SessionDriver.open(
        brief: _brief,
        files: driver.files,
        saved: result.encoded,
      );
      expect(again.session.restored, isA<RestoredRecipe$Ready>());
      await SessionDriver.until(() => again.session.preview!.isSettled);
      expect((await again.shown()).rgba, shown.rgba);
      expect(again.cutout.value.isCut, isTrue);

      // Finished again with another edit, the mask is the same file.
      again.session.crop.turn();
      final second = (await again.finish())!;
      expect(second.recipe.cutout!.baseMask, mask);
      expect(result.files.difference(second.files), {result.stillFile});
    },
  );

  test('an edit that is dropped, or that took its cut back, leaves no mask '
      'file', () async {
    final dropped = await SessionDriver.open(brief: _brief);
    await dropped.findSubject();
    await dropped.cut();
    dropped.session.discard();
    expect(await dropped.files.list(), isEmpty);

    final undone = await SessionDriver.open(brief: _brief);
    await undone.findSubject();
    await undone.cut();
    undone.session
      ..undo()
      ..acceptTool();
    undone.session.crop.turn();
    final result = (await undone.finish())!;
    expect(await undone.files.list(), {result.stillFile});
  });

  test('works with no segmentation at all', () async {
    final driver = await SessionDriver.open(brief: _brief);
    driver.session.enter(EditTool.cutout);
    expect(driver.session.canvasTool, driver.cutout);
    driver.cutout.viewChanged(SessionDriver.view);
    expect(driver.cutout.startPick(), isFalse);

    driver.stroke(MaskMode.erase, const ui.Offset(20, 15));
    driver.cutout.toggleOutline();
    driver.session.acceptTool();
    final result = (await driver.finish())!;

    expect(result.recipe.cutout!.baseMask, isNull);
    expect(result.files, {result.stillFile});
  });
}

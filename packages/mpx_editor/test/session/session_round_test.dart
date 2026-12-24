import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../render/render_fixtures.dart';
import 'session_driver.dart';

void main() {
  test('a whole round without a widget: open, every tool, some undone, a file, '
      'and open again to the same picture', () async {
    final directory = Directory.systemTemp.createTempSync('round');
    addTearDown(() => directory.deleteSync(recursive: true));
    final files = EditFiles.directory('${directory.path}/edits');
    final original = File('${directory.path}/original.png')
      ..writeAsBytesSync(await _png());
    final untouched = original.readAsBytesSync();
    final item = EditItem.photo(EditSource.file(original.path));

    final driver = await SessionDriver.open(
      item: item,
      files: files,
      encoder: DiskEncoder(),
    );
    final session = driver.session;

    session.enter(EditTool.frame);
    session.crop
      ..setRatio(const CropRatio.of(1, 1))
      ..turn()
      ..mirror();
    session.crop
      ..setAngle(EditAngle.degrees(12))
      ..turn();
    session
      ..undo()
      ..acceptTool();

    session.enter(EditTool.adjust);
    session.adjust
      ..setValue(AdjustTool.contrast, 0.4)
      ..setValue(AdjustTool.warmth, -0.5)
      ..setValue(AdjustTool.vignette, 0.8)
      ..pickTint(AdjustTintRange.shadows, const EditColor(0xFF00FF00));
    session
      ..undo()
      ..undo()
      ..redo()
      ..acceptTool();

    session.enter(EditTool.brush);
    for (final brush in PaintController.brushes) {
      session.paint.setBrush(brush);
      driver
        ..holdStroke()
        ..releaseStroke();
    }
    session.enter(EditTool.shapes);
    for (final shape in PaintShapeKind.values) {
      session.paint
        ..addShape(shape)
        ..releaseShape();
    }
    session.undo();
    session.enter(EditTool.stickers);
    driver.addSticker();
    session.entities.flip();
    session.entities.add(
      EntityPick.photo(
        asset: session.addAsset(await _png()),
        size: SourceSize(80, 60),
      ),
    );
    session.enter(EditTool.text);
    session.entities
      ..addText()
      ..editText('Hello')
      ..commitEdit();
    session.acceptTool();

    // A tool that was thought better of.
    session.enter(EditTool.turn);
    session.crop.turn();
    session.cancelTool();

    final recipe = driver.recipe;
    expect(recipe.geometry!.angle.degrees, closeTo(12, 0.01));
    expect(recipe.adjust!.valueOf(AdjustTool.vignette), greaterThan(0));
    expect(recipe.adjust!.tints, isEmpty);
    expect(recipe.paint!.items.length, greaterThan(6));
    expect(recipe.entities!.entities, hasLength(3));
    await SessionDriver.until(() => session.preview!.isSettled);
    expect(session.preview!.failure, isNull);
    final before = await driver.shown();

    final result = (await driver.finish())!;
    expect(result.recipe, recipe);
    final path = files.pathOf(result.stillFile!)!;
    expect(result.still!.path, path);
    final still = DiskEncoder.read(path);
    expect(await files.list(), result.files);
    expect(result.files, hasLength(2));
    expect(original.readAsBytesSync(), untouched);

    // As after a restart: only bytes and files are left.
    final again = await SessionDriver.open(
      item: item,
      files: EditFiles.directory('${directory.path}/edits'),
      encoder: DiskEncoder(),
      saved: Uint8List.fromList(result.encoded),
    );
    expect(again.recipe, recipe);
    expect((await again.shown()).rgba, before.rgba);
    expect(again.editing.canUndo, isFalse);

    // Every tool goes on from there, and a step taken back is no change.
    again.addSticker('sticker/2');
    final ids = [
      for (final entity in again.recipe.entities!.entities) entity.id,
    ];
    expect(ids.toSet(), hasLength(4));
    again.session.undo();
    expect(again.recipe, recipe);
    expect(again.editing.hasChanges, isFalse);

    again.session.crop.mirror();
    again.session.crop.mirror();
    expect(again.recipe.geometry, recipe.geometry);

    // The same recipe makes the same file.
    final (:rgba, :size) = await _still(item, again.recipe, files);
    expect(size, still.size);
    expect(rgba, still.rgba);
  });

  test('every scenario\'s photo comes back as it was left', () async {
    for (final scenario in [
      EditScenario.attach,
      EditScenario.avatar,
      EditScenario.avatarCropOnly,
      EditScenario.sticker,
      EditScenario.wallpaper,
    ]) {
      final brief = EditBrief(
        tools: SessionDriver.photoTools,
        frame: scenario.frame,
        output: scenario.output,
        hdOutput: scenario.hdOutput,
        alwaysResult: scenario.alwaysResult,
      );
      final first = await SessionDriver.open(brief: brief);
      first.session.crop
        ..turn()
        ..mirror();
      first.session.enter(EditTool.brush);
      first
        ..holdStroke()
        ..releaseStroke();
      first.session.acceptTool();
      final result = (await first.finish())!;

      final second = await SessionDriver.open(
        brief: brief,
        saved: result.encoded,
      );
      expect(second.recipe, result.recipe, reason: scenario.name);
      expect(second.editing.hasChanges, isFalse, reason: scenario.name);
      second.session.setPhotoHd(photoHd: true);
      final again = (await second.finish())!;
      expect(again.encoded, result.encoded, reason: scenario.name);
      expect(
        second.fakeFiles.files[again.stillFile],
        first.fakeFiles.files[result.stillFile],
        reason: scenario.name,
      );
    }
  });
}

Future<({Uint8List rgba, MediaDimensions size})> _still(
  EditItem item,
  EditRecipe recipe,
  EditFiles files,
) async {
  final directory = Directory.systemTemp.createTempSync('still');
  addTearDown(() => directory.deleteSync(recursive: true));
  final path = '${directory.path}/still';
  await EditRender.still(
    source: (item as EditItem$Photo).source,
    recipe: recipe,
    encoder: DiskEncoder(),
    outputPath: path,
    content: RenderContent(
      asset: files.sourceOf,
      entityPicture: SessionDriver.sticker,
    ),
  );
  final pixels = DiskEncoder.read(path);
  return (rgba: pixels.rgba, size: pixels.size);
}

Future<Uint8List> _png() async {
  final image = RenderFixtures.quarters();
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return bytes!.buffer.asUint8List();
}

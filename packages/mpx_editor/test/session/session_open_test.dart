import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import '../render/render_fixtures.dart';
import 'session_driver.dart';

void main() {
  test('opens on the untouched picture', () async {
    final driver = SessionDriver();
    expect(driver.session.value, const EditSessionState$Loading());
    expect(driver.session.recipe.value, isNull);
    expect(driver.session.preview, isNull);
    expect(() => driver.session.crop, throwsStateError);

    await driver.session.loaded;

    expect(driver.session.value, const EditSessionState$Editing());
    expect(driver.recipe, RenderFixtures.recipe());
    expect((await driver.shown()).quarters, 'RG/BY');
    expect(driver.session.restored, isNull);
    expect(driver.session.video, isNull);
  });

  test('a source nothing can read fails for good', () async {
    final recorder = RecordingDiagnostics.install();
    final driver = SessionDriver(
      item: EditItem.photo(EditSource.bytes(Uint8List.fromList([1, 2, 3]))),
    );

    expect(
      await driver.session.loaded,
      isA<EditSessionState$Failed>().having(
        (state) => (state.error as EditRenderFailed).code,
        'code',
        EditRenderFailed.unreadableSource,
      ),
    );
    expect(await driver.session.result, isNull);
    expect(
      recorder.errors.single,
      isMpxEvent(op: EditOp.notOpened, fields: {'what': 'session'}),
    );
  });

  test('a load that ends after the session was closed is ignored', () async {
    final driver = SessionDriver();
    driver.session.discard();
    expect(await driver.session.loaded, const EditSessionState$Closed());
    await SessionDriver.pump();
    await SessionDriver.pump();

    expect(driver.session.value, const EditSessionState$Closed());
    expect(driver.states, [const EditSessionState$Closed()]);
    expect(await driver.session.result, isNull);
  });

  test('a load that ends after the session was disposed is ignored', () async {
    final driver = SessionDriver();
    driver.session.dispose();
    await SessionDriver.pump();
    await SessionDriver.pump();

    expect(await driver.session.result, isNull);
  });

  group('a saved edit', () {
    test('opens as it was left', () async {
      final saved = RenderFixtures.recipe(
        geometry: GeometryPart.full(
          RenderFixtures.size,
        ).copyWith(quarterTurns: 1),
        adjust: AdjustPart(values: const {AdjustTool.exposure: 0.5}),
      );
      final driver = await SessionDriver.open(saved: _encoded(saved));

      expect(driver.recipe, saved);
      expect(driver.session.restored, RestoredRecipe.ready(saved));
      expect(driver.session.preview!.recipe, saved);
      expect(driver.session.preview!.isSettled, isTrue);
      expect(driver.session.crop.value.geometry, saved.geometry);
      expect(driver.session.adjust.value.part, saved.adjust);
      expect(driver.editing.hasChanges, isFalse);
      expect(await driver.finish(), isNull);
    });

    test('that does not read opens as no edit, and says why', () async {
      final driver = await SessionDriver.open(
        saved: utf8.encode('not a recipe'),
      );

      expect(driver.session.restored, isA<RestoredRecipe$Corrupt>());
      expect(driver.recipe.isEmpty, isTrue);
      expect(driver.editing.hasChanges, isFalse);
    });

    test('whose file is gone opens as no edit at all', () async {
      final photo = RecipeAssetId('photo.png');
      final saved = RenderFixtures.recipe(
        adjust: AdjustPart(values: const {AdjustTool.exposure: 0.5}),
        entities: EntitiesPart([
          EditEntity$Photo(
            id: const EntityId('1'),
            placement: EntityPlacement(center: SourcePoint(40, 30)),
            asset: photo,
            baseSize: SourceSize(8, 8),
          ),
        ]),
      );
      final driver = await SessionDriver.open(saved: _encoded(saved));

      expect(driver.session.restored, RestoredRecipe$MissingAssets({photo}));
      expect(driver.recipe.isEmpty, isTrue);
    });
  });

  test(
    'a fixed frame is on the picture from the start and is no change',
    () async {
      final driver = await SessionDriver.open(
        brief: const EditBrief(
          tools: {EditTool.frame},
          frame: CropFrame.locked(ratio: 1),
        ),
      );

      expect(driver.recipe.geometry, isNotNull);
      expect(driver.session.preview!.frame.size.aspectRatio, 1);
      expect(driver.editing.hasChanges, isFalse);
      expect(await driver.finish(), isNull);
    },
  );

  group('files', () {
    EditFilesContract.run(EditFiles.memory);
    EditFilesContract.run(FakeEditFiles.new);
    EditFilesContract.run(() {
      final parent = Directory.systemTemp.createTempSync('files');
      addTearDown(() => parent.deleteSync(recursive: true));
      // Not there yet.
      return EditFiles.directory('${parent.path}/edits');
    });

    test('a directory gives paths an encoder can write at, and leaves alone '
        'what cannot be its own', () async {
      final parent = Directory.systemTemp.createTempSync('files');
      addTearDown(() => parent.deleteSync(recursive: true));
      final files = EditFiles.directory('${parent.path}/edits');
      await files.prepare();
      final name = RecipeAssetId('still.jpg');
      File(files.pathOf(name)!).writeAsStringSync('still');
      final hidden = File('${parent.path}/edits/.keep')..createSync();
      final folder = Directory('${parent.path}/edits/folder')..createSync();

      expect(await files.list(), {name});
      expect(await files.sweep(keep: {}), {name});
      expect(hidden.existsSync(), isTrue);
      expect(folder.existsSync(), isTrue);
    });
  });
}

Uint8List _encoded(EditRecipe recipe) =>
    Uint8List.fromList(const EditRecipeBytesCodec().encode(recipe));

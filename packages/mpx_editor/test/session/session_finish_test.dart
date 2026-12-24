import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import '../render/render_fixtures.dart';
import 'session_driver.dart';

void main() {
  group('the result', () {
    test(
      'is the recipe, its bytes, the settings and the rendered file',
      () async {
        final driver = await SessionDriver.open();
        driver.session.crop.mirror();
        final recipe = driver.recipe;

        final result = (await driver.finish())!;

        expect(result.recipe, recipe);
        expect(
          RestoredRecipe.read(result.encoded, hasAsset: (_) => false),
          RestoredRecipe.ready(recipe),
        );
        expect(result.settings, const ExportSettings());
        expect(result.files, {result.stillFile});
        expect(driver.fakeFiles.files.keys, [result.stillFile]);
        expect(result.stillFile!.value, endsWith('.jpg'));
        expect(result.still!.size, RenderFixtures.size);
        expect(result.overlay, isNull);
        expect(driver.session.value, EditSessionState$Closed(result));
        expect(driver.pixels.requests.single.format, StillFormat.jpeg);
      },
    );

    test('is none when nothing changed, or when it was changed back', () async {
      final driver = await SessionDriver.open();
      driver.session.crop
        ..mirror()
        ..mirror();
      expect(driver.editing.canUndo, isTrue);

      expect(await driver.finish(), isNull);
      expect(driver.session.value, const EditSessionState$Closed());
      expect(driver.pixels.requests, isEmpty);
      expect(driver.fakeFiles.writes, isEmpty);
    });

    test('is made without a change where the brief asks for one', () async {
      final driver = await SessionDriver.open(
        brief: const EditBrief(
          tools: {EditTool.frame},
          frame: CropFrame.locked(ratio: 1, shape: CropShape.ellipse()),
          output: OutputSpec(maxSide: 30),
          alwaysResult: true,
        ),
      );
      expect(driver.editing.hasChanges, isFalse);

      final result = (await driver.finish())!;
      expect(result.still!.size, const MediaDimensions(30, 30));
      expect(result.recipe.geometry, isNotNull);
    });

    test('a fixed frame is in it also when the change was another', () async {
      final driver = await SessionDriver.open(
        brief: const EditBrief(
          tools: SessionDriver.photoTools,
          frame: CropFrame.locked(ratio: 1),
        ),
      );
      driver.addShape();

      final result = (await driver.finish())!;
      expect(result.still!.size, const MediaDimensions(60, 60));
    });

    test('high quality alone is worth one, and is not an edit', () async {
      final driver = await SessionDriver.open(
        brief: const EditBrief(
          tools: SessionDriver.photoTools,
          output: OutputSpec(maxSide: 40),
          hdOutput: OutputSpec(),
        ),
      );
      driver.session.setPhotoHd(photoHd: true);
      expect(driver.editing.hasChanges, isFalse);

      final result = (await driver.finish())!;
      expect(result.settings.photoHd, isTrue);
      expect(result.recipe.isEmpty, isTrue);
      expect(result.still!.size, RenderFixtures.size);
    });

    test('has a text still being typed', () async {
      final driver = await SessionDriver.open();
      driver.session.entities
        ..addText()
        ..editText('Hi');

      final result = (await driver.finish())!;
      final text = result.recipe.entities!.entities.single as EditEntity$Text;
      expect(text.text, 'Hi');
    });
  });

  group('Done', () {
    test('taps in a burst make one result', () async {
      final driver = await SessionDriver.open();
      driver.addShape();

      expect(
        [for (var i = 0; i < 6; i++) driver.session.done()],
        [true, ...List.filled(5, false)],
      );
      final result = await driver.session.result;
      expect(driver.session.done(), isFalse);
      await SessionDriver.pump();

      expect(driver.pixels.requests, hasLength(1));
      expect(driver.fakeFiles.writes, [result!.stillFile]);
    });

    test('is refused while a tool is busy, and taken once it is not', () async {
      final driver = await SessionDriver.open();
      driver.session.enter(EditTool.brush);
      driver.holdStroke();
      expect(driver.session.done(), isFalse);
      expect(driver.editing.isBusy, isTrue);

      driver.releaseStroke();
      expect(driver.editing.isBusy, isFalse);
      final result = await driver.finish();
      expect(result!.recipe.paint!.items, hasLength(1));
    });

    test('is refused while the crop moves to its place', () async {
      final driver = await SessionDriver.open();
      driver.startTurn();
      expect(driver.session.done(), isFalse);

      driver.session.crop.advance(const Duration(seconds: 2));
      driver.session.crop.advance(const Duration(seconds: 2));
      expect(driver.editing.isBusy, isFalse);
      expect(driver.session.done(), isTrue);
      await driver.session.result;
    });

    test('is refused while the host is asked for content; its answer is a '
        'step', () async {
      final driver = await SessionDriver.open();
      final answer = Completer<EntityPick?>();
      final picked = driver.session.entities.pick(() => answer.future);
      expect(driver.session.done(), isFalse);

      answer.complete(
        EntityPick.host(
          content: const HostContentKey('sticker/1'),
          size: SourceSize(1, 1),
        ),
      );
      await picked;
      expect(driver.editing.isBusy, isFalse);
      expect(driver.recipe.entities!.entities, hasLength(1));
    });

    test('tells how far it is, only forward', () async {
      final driver = await SessionDriver.open();
      driver.addShape();
      driver.states.clear();
      await driver.finish();

      final progress = [
        for (final state in driver.states)
          if (state case EditSessionState$Finishing(:final progress)) progress,
      ];
      expect(progress.first, 0);
      expect(progress.length, greaterThan(2));
      expect(progress, [...progress]..sort());
    });
  });

  group('Done taken back', () {
    test('before anything is written: the user is where they were', () async {
      final driver = await SessionDriver.open();
      driver.session.enter(EditTool.shapes);
      driver.addShape();
      final before = driver.session.value;
      driver.session
        ..done()
        ..cancelDone();

      expect(driver.session.value, before);
      await SessionDriver.pump();
      expect(driver.session.value, before);
      expect(driver.fakeFiles.files, isEmpty);
      expect(driver.session.undo(), isTrue);
    });

    test(
      'while the file is written: the file goes, and Done works again',
      () async {
        final driver = await SessionDriver.open();
        driver
          ..addShape()
          ..pixels.hold = true;
        driver.session.done();
        await SessionDriver.until(() => driver.pixels.requests.isNotEmpty);
        driver.session.cancelDone();
        expect(driver.editing.failure, isNull);

        driver.pixels.answerHeld();
        await SessionDriver.pump();
        expect(driver.fakeFiles.files, isEmpty);
        expect(driver.session.value, isA<EditSessionState$Editing>());

        driver.pixels.hold = false;
        final result = (await driver.finish())!;
        expect(driver.fakeFiles.files.keys, [result.stillFile]);
      },
    );

    test('and done again before the first writer is through', () async {
      final directory = Directory.systemTemp.createTempSync('session');
      addTearDown(() => directory.deleteSync(recursive: true));
      final slow = _HeldEncoder();
      final driver = await SessionDriver.open(
        files: EditFiles.directory(directory.path),
        encoder: slow,
      );
      driver.addShape();
      driver.session.done();
      await SessionDriver.until(() => slow.paths.length == 1);
      driver.session
        ..cancelDone()
        ..done();
      await SessionDriver.until(() => slow.paths.length == 2);
      slow.release();

      final result = (await driver.session.result)!;
      await SessionDriver.until(() => directory.listSync().length == 1);
      expect(
        directory.listSync().single.path,
        '${directory.path}/${result.stillFile!.value}',
      );
      expect(slow.paths.toSet(), hasLength(2));
    });

    test('by a dispose: no result, no file', () async {
      final driver = await SessionDriver.open();
      driver
        ..addShape()
        ..pixels.hold = true;
      driver.session.done();
      await SessionDriver.until(() => driver.pixels.requests.isNotEmpty);
      driver.session.dispose();

      expect(await driver.session.result, isNull);
      driver.pixels.answerHeld();
      await SessionDriver.pump();
      expect(driver.fakeFiles.files, isEmpty);
    });
  });

  test('done again at once: the first one, late, leaves the pictures of the '
      'second one alone', () async {
    final driver = await SessionDriver.open();
    final photo = driver.session.addAsset(await _png());
    driver.session.entities.add(
      EntityPick.photo(asset: photo, size: SourceSize(80, 60)),
    );
    final files = driver.fakeFiles;
    // The still's bytes, then the picture's, for each.
    files.hold = true;
    driver.session.done();
    await SessionDriver.until(() => files.held.length == 1);
    files.held[0].complete();
    await SessionDriver.until(() => files.held.length == 2);
    driver.session.cancelDone();
    expect(driver.session.done(), isTrue);
    await SessionDriver.until(() => files.held.length == 3);
    files.held[2].complete();
    await SessionDriver.until(() => files.held.length == 4);
    files.held[3].complete();
    final closed = await driver.settled() as EditSessionState$Closed;
    files.held[1].complete();
    await SessionDriver.pump();
    expect(driver.fakeFiles.files.keys.toSet(), closed.result!.files);
    expect(closed.result!.files, contains(photo));
  });

  group('a render that fails', () {
    test(
      'returns to editing with the reason, and can be tried again',
      () async {
        final recorder = RecordingDiagnostics.install();
        final driver = await SessionDriver.open();
        driver.session.enter(EditTool.shapes);
        driver.addShape();
        const failure = PixelEncodeFailed(PixelEncodeFailed.unwritable);
        driver.pixels.failure = failure;
        driver.session.done();

        expect(await driver.settled(), isA<EditSessionState$Editing>());
        expect(driver.editing.failure, failure);
        expect(
          recorder.errors.single,
          isMpxEvent(
            op: EditOp.notFinished,
            fields: {'what': 'session'},
            error: failure,
          ),
        );
        expect(driver.editing.tool, EditTool.shapes);
        expect(driver.items, 1);
        expect(driver.fakeFiles.files, isEmpty);

        driver.pixels.failure = null;
        expect(await driver.finish(), isNotNull);
        expect(driver.pixels.requests, hasLength(2));
      },
    );

    test('says so until the next step', () async {
      final driver = await SessionDriver.open();
      driver.addShape();
      driver.pixels.failure = const PixelEncodeFailed('full');
      driver.session.done();
      await driver.settled();
      expect(driver.editing.failure, isNotNull);

      driver.addShape();
      expect(driver.editing.failure, isNull);
    });

    test('for a sticker the host has no picture of', () async {
      final driver = await SessionDriver.open(
        entityPicture: (key, maxSide) async => null,
      );
      driver.addSticker();
      driver.session.done();
      await driver.settled();

      expect(
        driver.editing.failure,
        isA<EditRenderFailed>().having(
          (failure) => failure.code,
          'code',
          EditRenderFailed.missingContent,
        ),
      );
    });

    test('in its files: what was written of it goes', () async {
      final driver = await SessionDriver.open();
      final photo = driver.session.addAsset(await _png());
      driver.session.entities.add(
        EntityPick.photo(asset: photo, size: SourceSize(80, 60)),
      );
      driver.fakeFiles.failure = const FileSystemException('no space');
      driver.session.done();
      await driver.settled();

      expect(driver.editing.failure, isA<FileSystemException>());
      expect(driver.fakeFiles.files, isEmpty);
      driver.fakeFiles.failure = null;
      final result = (await driver.finish())!;
      expect(driver.fakeFiles.files.keys.toSet(), result.files);
      expect(result.files, {photo, result.stillFile});
    });
  });

  group('the files of a recipe', () {
    test('are written at Done, the ones it still names only', () async {
      final driver = await SessionDriver.open();
      final session = driver.session;
      final bytes = await _png();
      final (kept, dropped) = (
        session.addAsset(bytes),
        session.addAsset(bytes, extension: 'jpg'),
      );
      expect(kept, isNot(dropped));
      expect(dropped.value, endsWith('.jpg'));
      for (final asset in [kept, dropped]) {
        session.entities.add(
          EntityPick.photo(asset: asset, size: SourceSize(80, 60)),
        );
      }
      session.entities.remove();
      expect(driver.fakeFiles.files, isEmpty);

      final result = (await driver.finish())!;

      expect(result.recipe.assets, {kept});
      expect(result.files, {kept, result.stillFile});
      expect(driver.fakeFiles.files.keys.toSet(), result.files);
      expect(driver.fakeFiles.files[kept], bytes);
    });

    test('are not written when the session is discarded', () async {
      final driver = await SessionDriver.open();
      driver.session.entities.add(
        EntityPick.photo(
          asset: driver.session.addAsset(await _png()),
          size: SourceSize(80, 60),
        ),
      );
      driver.session.discard();
      await SessionDriver.pump();

      expect(await driver.session.result, isNull);
      expect(driver.fakeFiles.writes, isEmpty);
    });

    test('of the result before stay until the host lets them go', () async {
      final files = FakeEditFiles();
      final first = await SessionDriver.open(files: files);
      final photo = first.session.addAsset(await _png());
      first.session.entities.add(
        EntityPick.photo(asset: photo, size: SourceSize(80, 60)),
      );
      final old = (await first.finish())!;

      final second = await SessionDriver.open(files: files, saved: old.encoded);
      second.session.crop.turn();
      final next = (await second.finish())!;
      expect(files.files.keys.toSet(), {...old.files, ...next.files});

      await files.delete(old.files.difference(next.files));
      expect(files.files.keys.toSet(), {photo, next.stillFile});
      // What a host does at start, with a file nobody stored a name of.
      await files.write(RecipeAssetId('orphan.png'), Uint8List(1));
      expect(await files.sweep(keep: next.files), {
        RecipeAssetId('orphan.png'),
      });
    });
  });
}

Future<Uint8List> _png() async {
  final image = RenderFixtures.quarters();
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return bytes!.buffer.asUint8List();
}

/// Writes its files only when it is let.
final class _HeldEncoder implements PixelEncoder {
  final DiskEncoder _disk = DiskEncoder();
  final List<String?> paths = [];
  final Completer<void> _gate = Completer();

  void release() => _gate.complete();

  @override
  Set<StillFormat> get formats => _disk.formats;

  @override
  Future<EncodedPixels> encode(
    PixelImage pixels, {
    required StillFormat format,
    int quality = 87,
    bool alpha = false,
    String? outputPath,
  }) async {
    paths.add(outputPath);
    await _gate.future;
    return _disk.encode(
      pixels,
      format: format,
      quality: quality,
      alpha: alpha,
      outputPath: outputPath,
    );
  }
}

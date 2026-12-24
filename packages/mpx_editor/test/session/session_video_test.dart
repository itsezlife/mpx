import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../render/render_fixtures.dart';
import 'session_driver.dart';

const _tools = {
  EditTool.frame,
  EditTool.turn,
  EditTool.mirror,
  EditTool.brush,
  EditTool.stickers,
  EditTool.trim,
  EditTool.mute,
  EditTool.quality,
  EditTool.cover,
};

final class _Video {
  _Video({
    VideoEditLimits limits = const VideoEditLimits(),
    bool alwaysResult = false,
    this.settings = const ExportSettings(),
    this.surface,
  }) : brief = EditBrief(
         tools: _tools,
         videoLimits: limits,
         alwaysResult: alwaysResult,
       );

  static const size = MediaDimensions(1920, 1080);
  static const duration = Duration(seconds: 60);

  final EditBrief brief;
  final ExportSettings settings;
  final FakeVideoSurface? surface;

  EditItem get item => EditItem.video(
    surface: surface ?? FakeVideoSurface(size: size),
    source: const SourceVideo(
      dimensions: size,
      duration: duration,
      codec: SourceCodec.h264,
      videoBitrate: 8000000,
      frameRate: 25,
      hasAudio: true,
    ),
  );

  Future<SessionDriver> open() =>
      SessionDriver.open(item: item, brief: brief, settings: settings);
}

void main() {
  test('the blur brush is there for a photo and not for a video', () async {
    final video = await _Video().open();
    final photo = await SessionDriver.open();

    expect(video.session.paint.brushes, isNot(contains(PaintBrush.blur)));
    expect(photo.session.paint.brushes, contains(PaintBrush.blur));
  });

  test('trim, mute and cover are steps of the one history, outside of any '
      'tool', () async {
    final driver = await _Video(
      limits: const VideoEditLimits(hasCover: true),
    ).open();
    final (session, video) = (driver.session, driver.session.video!);
    expect(session.preview, isA<EditPreview$Video>());

    video.moveHandle(VideoHandle.end, const Duration(seconds: 30));
    session.crop.turn();
    video.toggleMute();
    video.openCover()!
      ..moveTo(const Duration(seconds: 5))
      ..confirm();
    expect(driver.recipe.video!.cover, isNotNull);

    session.undo();
    expect(video.value.part!.cover, isNull);
    session.undo();
    expect(video.value.isMuted, isFalse);
    expect(driver.recipe.geometry, isNotNull);
    session.undo();
    expect(driver.recipe.geometry, isNull);
    session.undo();
    expect(driver.recipe.isEmpty, isTrue);
    expect(video.value.range.end, _Video.duration);
  });

  test('a saved enhance, which no video draws, is not shown and not dropped: '
      'the export is what refuses it', () async {
    final chain = FakeVideoEffectChain();
    final saved = EditRecipe(
      source: const RecipeSource(_Video.size),
      adjust: AdjustPart(
        values: const {AdjustTool.exposure: 0.5, AdjustTool.enhance: 0.5},
      ),
    );
    final driver = await SessionDriver.open(
      item: _Video(
        surface: FakeVideoSurface(size: _Video.size, effects: chain),
      ).item,
      brief: const EditBrief(tools: {..._tools, EditTool.adjust}),
      saved: Uint8List.fromList(const EditRecipeBytesCodec().encode(saved)),
    );
    expect(driver.session.adjust.tools, isNot(contains(AdjustTool.enhance)));
    expect(chain.adjust.value!.values.keys, [AdjustTool.exposure]);

    driver.session.video!.toggleMute();
    final result = (await driver.finish())!;

    expect(result.recipe.adjust, saved.adjust);
  });

  test('the result has the recipe, the settings with the step that was shown, '
      'and the picture that stands for the video', () async {
    final driver = await _Video().open();
    final video = driver.session.video!..toggleMute();
    final step = video.value.quality.step;

    final result = (await driver.finish())!;

    expect(result.recipe.video!.muted, isTrue);
    expect(result.settings.videoStep, step);
    expect(result.overlay, isNull);
    expect(result.files, {result.stillFile});
    expect(result.still!.size, _Video.size);
  });

  test(
    'the picture that stands for it: which one, and with the edit',
    () async {
      const at = Duration(seconds: 5);
      for (final (reason, edit, time) in [
        ('the first frame', (VideoEditController _) {}, Duration.zero),
        (
          'the first that is kept',
          (VideoEditController video) =>
              video.moveHandle(VideoHandle.start, at),
          at,
        ),
        (
          'the cover',
          (VideoEditController video) => video.openCover()!
            ..moveTo(at * 2)
            ..confirm(),
          at * 2,
        ),
      ]) {
        final driver = await _Video(
          limits: const VideoEditLimits(hasCover: true),
        ).open();
        edit(driver.session.video!);
        driver
          ..addSticker()
          ..session.crop.turn();
        final frames = driver.frames..requests.clear();
        final result = (await driver.finish())!;
        expect(frames.requests.last.position, time, reason: reason);
        // Turned, with the sticker in its middle.
        expect(
          result.still!.size,
          const MediaDimensions(1080, 1920),
          reason: reason,
        );
        final still = FakePixelEncoder.decode(
          driver.fakeFiles.files[result.stillFile]!,
        );
        expect(still.at(540, 960), [255, 0, 255, 255], reason: reason);
        expect(still.at(5, 5), isNot([255, 0, 255, 255]), reason: reason);
      }
    },
  );

  test("a picture for a cover is cut to the video's shape and has none of its "
      'edit', () async {
    final driver = await _Video(
      limits: const VideoEditLimits(hasCover: true),
    ).open();
    driver.addSticker();
    // 80 x 60: red, green, blue and white quarters.
    final cover = driver.session.addAsset(await RenderFixtures.png());
    await driver.session.video!.openCover()!.pickImage(() async => cover);
    final result = (await driver.finish())!;
    final still = FakePixelEncoder.decode(
      driver.fakeFiles.files[result.stillFile]!,
    );
    expect(still.size, const MediaDimensions(80, 45));
    expect(still.at(40, 22), isNot([255, 0, 255, 255]));
    expect(result.files, {result.stillFile, result.overlay, cover});
  });

  test('a frame that cannot be read is no reason to fail', () async {
    final driver = await _Video().open();
    driver.frames.failure = const VideoFrameFailed(VideoFrameFailed.unreadable);
    driver.session.video!.toggleMute();
    final result = (await driver.finish())!;
    expect(result.recipe.video!.muted, isTrue);
    expect(result.files, isEmpty);
  });

  group('saved while the user goes on', () {
    test('it has the finished steps, and the session edits on', () async {
      final driver = await _Video(
        limits: const VideoEditLimits(uploadLimit: 1000),
      ).open();
      final session = driver.session;
      session.video!.toggleMute();
      final saving = session.save();
      session.crop.turn();
      final first = await saving;
      expect(first.recipe.video!.muted, isTrue);
      expect(first.recipe.geometry, isNull);
      expect(driver.editing.canUndo, isTrue);
      final second = await session.save();
      expect(second.recipe.geometry, isNotNull);
      expect(first.files.intersection(second.files), isEmpty);
      expect(driver.states, isNot(contains(isA<EditSessionState$Closed>())));
    });

    test('a file an earlier one owns stays when a later one fails', () async {
      final driver = await _Video(
        limits: const VideoEditLimits(hasCover: true),
      ).open();
      final session = driver.session;
      final cover = session.addAsset(await RenderFixtures.png());
      await session.video!.openCover()!.pickImage(() async => cover);
      final first = await session.save();
      final before = {...driver.fakeFiles.files.keys};
      expect(before, first.files);

      session.video!.toggleMute();
      driver.pixels.failure = const PixelEncodeFailed('full');
      await expectLater(session.save(), throwsA(isA<PixelEncodeFailed>()));
      expect(driver.fakeFiles.files.keys, before);
      expect(driver.editing.failure, isNull);

      driver.pixels.failure = null;
      final token = CancellationToken();
      final saving = session.save(cancellation: token);
      token.cancel();
      await expectLater(saving, throwsA(isA<EditRenderFailed>()));
      expect(driver.fakeFiles.files.keys, before);
    });

    test('not before it is loaded, nor after its end', () async {
      final driver = await _Video().open();
      driver.session.discard();
      await expectLater(driver.session.save(), throwsStateError);
    });
  });

  test('nothing changed is no result; another step alone is one', () async {
    final unchanged = await _Video().open();
    expect(await unchanged.finish(), isNull);
    final kept = await _Video(
      settings: const ExportSettings(videoStep: CompressionPreset.side1280),
    ).open();
    expect(await kept.finish(), isNull);

    final driver = await _Video().open();
    driver.session.video!.selectStep(CompressionPreset.side854);
    expect(driver.editing.hasChanges, isFalse);
    final result = (await driver.finish())!;
    expect(result.recipe.isEmpty, isTrue);
    expect(result.settings.videoStep, CompressionPreset.side854);
  });

  test('what is drawn over it becomes one image of the whole upright picture, '
      'which preparation takes', () async {
    final driver = await _Video().open();
    driver.addSticker();
    driver.session.crop.turn();
    final result = (await driver.finish())!;

    expect(result.files, {result.overlay, result.stillFile});
    final overlay = FakePixelEncoder.decode(
      driver.fakeFiles.files[result.overlay]!,
    );
    // Neither the turn nor the video is in it.
    expect(overlay.size, _Video.size);
    expect(driver.pixels.requests.first.format, StillFormat.png);
    expect(overlay.at(0, 0), [0, 0, 0, 0]);
    expect(overlay.at(960, 540), [255, 0, 255, 255]);
    expect(
      PreparationEdits(
        recipe: result.recipe,
        settings: result.settings,
        overlay: result.overlay,
        directory: 'edits',
      ).files,
      hasLength(1),
    );
  });

  test('what moves is not in that image; alone it makes none', () async {
    void addMoving(SessionDriver driver) => driver.session.entities.add(
      EntityPick.host(
        content: const HostContentKey('moving'),
        size: SourceSize(512, 512),
        animated: true,
      ),
    );
    final alone = await _Video().open();
    addMoving(alone);
    final none = (await alone.finish())!;
    expect(none.overlay, isNull);
    expect(none.recipe.entities!.entities, hasLength(1));

    final driver = await _Video().open();
    addMoving(driver);
    driver.session.enter(EditTool.brush);
    driver
      ..holdStroke()
      ..releaseStroke();
    final overlay = (await driver.finish())!.overlay;
    final image = FakePixelEncoder.decode(driver.fakeFiles.files[overlay]!);
    expect(image.at(960, 540), [0, 0, 0, 0]);
    expect(image.rgba.any((value) => value != 0), isTrue);
  });

  test('its size follows the other tools', () async {
    final driver = await _Video().open();
    final video = driver.session.video!;
    final before = video.value.output.compression.size;
    driver.session.crop.turn();

    expect(
      video.value.output.compression.size,
      MediaDimensions(before.height, before.width),
    );
  });

  test('Done is refused while a cover is picked and when the file would be '
      'too large', () async {
    final driver = await _Video(
      limits: const VideoEditLimits(hasCover: true, uploadLimit: 1000),
    ).open();
    final video = driver.session.video!;
    final cover = video.openCover()!;
    expect(driver.editing.isBusy, isTrue);
    expect(driver.session.done(), isFalse);
    cover.confirm();

    expect(driver.editing.isBusy, isFalse);
    expect(video.value.refusal, isA<VideoEditRefusal$TooLarge>());
    expect(driver.session.done(), isFalse);
    expect(driver.session.value, isA<EditSessionState$Editing>());
  });

  test(
    'the bounds of the brief hold from the start and are no change',
    () async {
      final driver = await _Video(
        limits: const VideoEditLimits(
          maxDuration: Duration(seconds: 10),
          alwaysMuted: true,
        ),
        alwaysResult: true,
      ).open();
      expect(driver.editing.hasChanges, isFalse);

      final result = (await driver.finish())!;
      expect(result.recipe.video!.muted, isTrue);
      expect(result.recipe.video!.trim!.end, const Duration(seconds: 10));
    },
  );

  test('waits for its surface, and fails with it', () async {
    final surface = FakeVideoSurface(size: _Video.size, autoReady: false);
    final driver = SessionDriver(
      item: _Video(surface: surface).item,
      brief: const EditBrief(tools: _tools),
    );
    await SessionDriver.pump();
    expect(driver.session.value, const EditSessionState$Loading());
    surface.fail();

    expect(await driver.session.loaded, isA<EditSessionState$Failed>());
  });
}

extension on SessionDriver {
  FakeVideoFrameReader get frames =>
      (session.item as EditItem$Video).surface.frames as FakeVideoFrameReader;
}

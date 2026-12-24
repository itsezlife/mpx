import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import '../render/render_fixtures.dart';
import 'session_driver.dart';

/// A sticker of 20 x 20 in a picture of 80 x 60.
EditEntity$Host _entity(
  String id, {
  String? content,
  double x = 40,
  bool animated = true,
}) => EditEntity$Host(
  id: EntityId(id),
  placement: EntityPlacement(center: SourcePoint(x, 30)),
  content: HostContentKey(content ?? id),
  hint: HostContentHint.sticker,
  baseSize: SourceSize(20, 20),
  animated: animated,
);

EditEntity$Host _still(String id, {double x = 40}) =>
    _entity(id, x: x, animated: false);

/// `a`, what [content] is, and `b`, in white squares of 10 in the middle, the
/// picture one of 12.
EditEntity$Text _text(
  String content, {
  EntityTextStyle style = EntityTextStyle.plain,
}) => EditEntity$Text(
  id: const EntityId('text'),
  placement: EntityPlacement(center: SourcePoint(40, 30)),
  text: 'a*b',
  style: style,
  color: const EditColor(0xFFFFFFFF),
  typeface: const TypefaceKey('default'),
  align: EntityTextAlign.center,
  size: 1 / 8,
  maxWidth: 70,
  pictures: [InlinePicture(start: 1, end: 2, content: HostContentKey(content))],
);

Uint8List _bytesOf(EditRecipe recipe) =>
    Uint8List.fromList(const EditRecipeBytesCodec().encode(recipe));

/// A host with a directory for the files and things that move.
final class _Host {
  _Host([Map<String, FakeMovingContent>? contents])
    : contents = contents ?? {'duck': FakeMovingContent()},
      directory = Directory.systemTemp.createTempSync('session_motion_') {
    addTearDown(() => directory.deleteSync(recursive: true));
  }

  final Map<String, FakeMovingContent> contents;
  final Directory directory;

  FakeMovingContent get duck => contents['duck']!;

  Set<String> get files => {
    for (final file in directory.listSync()) file.uri.pathSegments.last,
  };

  String pathOf(RecipeAssetId name) => '${directory.path}/${name.value}';
  FrameLoopFile loopOf(MovingOverlay overlay) =>
      FrameLoopFile.read(File(pathOf(overlay.loop)).readAsBytesSync());
  PixelImage imageOf(RecipeAssetId name) => DiskEncoder.read(pathOf(name));

  Future<SessionDriver> photo(
    List<EditEntity> entities, {
    GeometryPart? geometry,
    EditBrief brief = const EditBrief(
      tools: SessionDriver.photoTools,
      alwaysResult: true,
    ),
    EditPlatform platform = EditPlatform.android,
    EditFiles? files,
    Uint8List? saved,
  }) => SessionDriver.open(
    brief: brief,
    platform: platform,
    files: files ?? EditFiles.directory(directory.path),
    encoder: files == null ? DiskEncoder() : null,
    saved:
        saved ??
        _bytesOf(
          RenderFixtures.recipe(
            entities: EntitiesPart(entities),
            geometry: geometry,
          ),
        ),
    entityPicture: _picture,
  );

  Future<SessionDriver> video(List<EditEntity> entities) {
    const size = MediaDimensions(1920, 1080);
    const duration = Duration(seconds: 60);
    return SessionDriver.open(
      item: EditItem.video(
        surface: FakeVideoSurface(size: size),
        source: const SourceVideo(
          dimensions: size,
          duration: duration,
          codec: SourceCodec.h264,
          videoBitrate: 8000000,
          frameRate: 25,
          hasAudio: true,
        ),
      ),
      brief: const EditBrief(
        alwaysResult: true,
        tools: {EditTool.frame, EditTool.stickers, EditTool.trim},
      ),
      files: EditFiles.directory(directory.path),
      encoder: DiskEncoder(),
      saved: _bytesOf(
        EditRecipe(
          source: const RecipeSource(size, duration: duration),
          entities: EntitiesPart(entities),
        ),
      ),
      entityPicture: _picture,
    );
  }

  Future<HostPicture?> _picture(HostContentKey key, int maxSide) async =>
      contents[key.value]?.picture() ??
      await SessionDriver.sticker(key, maxSide);
}

void main() {
  group('a photo with something that moves', () {
    test(
      'becomes a short video: the whole picture, and the loop over it',
      () async {
        final host = _Host();
        final driver = await host.photo([
          _still('below', x: 20),
          _entity('duck', x: 60),
          _still('above', x: 65),
        ]);
        final result = (await driver.finish())!;
        final motion = result.motion!;
        final picture = motion.picture!;

        expect(result.becomesVideo, isTrue);
        expect(result.motionLoss, isNull);
        expect(picture.duration, const Duration(seconds: 1));
        expect(picture.frameRate, 30);
        expect(picture.size, const MediaDimensions(80, 60));
        // What is below is in it, what moves and what is above are not.
        final image = host.imageOf(picture.file);
        expect(image.at(20, 30), [255, 0, 255, 255]);
        expect(image.at(60, 30), isNot([0, 0, 128, 255]));
        expect(image.at(70, 30), isNot([255, 0, 255, 255]));
        final above = host.imageOf(motion.above!);
        expect(
          above.at(65 * above.size.width ~/ 80, 30 * above.size.height ~/ 60),
          [255, 0, 255, 255],
        );
        expect(
          above.at(
            20 * above.size.width ~/ 80,
            30 * above.size.height ~/ 60,
          )[3],
          0,
        );

        final overlay = motion.overlays.single;
        expect(overlay.center, SourcePoint(60, 30));
        expect(overlay.size, SourceSize(20, 20));
        expect(host.loopOf(overlay).loop.length, 30);

        // The still is all of it at its first frame, for what stands for it.
        expect(host.imageOf(result.stillFile!).at(52, 30), [0, 0, 128, 255]);
        expect(result.overlay, isNull);
        expect(result.files.map((name) => name.value).toSet(), host.files);
        // The recipe knows nothing of it.
        expect(result.recipe.assets, isEmpty);
        expect(host.duck.open, lessThanOrEqualTo(1));
      },
    );

    test('is the whole picture also when it is cropped', () async {
      final host = _Host();
      final driver = await host.photo(
        [_entity('duck', x: 20)],
        geometry: GeometryPart(
          center: SourcePoint(20, 30),
          size: SourceSize(40, 60),
        ),
      );
      final result = (await driver.finish())!;
      expect(result.still!.size, const MediaDimensions(40, 60));
      expect(result.motion!.picture!.size, const MediaDimensions(80, 60));
      final edits = PreparationEdits(
        directory: host.directory.path,
        recipe: result.recipe,
        motion: result.motion,
      );
      expect(
        edits.files,
        containsAll([
          for (final name in result.motion!.assets) host.pathOf(name),
        ]),
      );
    });

    test('lasts no longer than the brief allows', () async {
      final host = _Host({
        'duck': FakeMovingContent(duration: const Duration(seconds: 5)),
      });
      final driver = await host.photo(
        [_entity('duck')],
        brief: const EditBrief(
          alwaysResult: true,
          tools: SessionDriver.photoTools,
          videoLimits: VideoEditLimits(maxDuration: Duration(seconds: 2)),
        ),
      );
      final motion = (await driver.finish())!.motion!;
      expect(motion.picture!.duration, const Duration(seconds: 2));
      expect(motion.overlays.single.period, const Duration(seconds: 2));
      expect(host.loopOf(motion.overlays.single).loop.length, 60);
    });

    test('the same twice shares a file', () async {
      final host = _Host();
      final driver = await host.photo([
        _entity('1', content: 'duck', x: 20),
        _entity('2', content: 'duck', x: 60),
      ]);
      final result = (await driver.finish())!;
      expect(result.motion!.overlays, hasLength(2));
      expect(host.files.where((name) => name.endsWith('.mpxf')), hasLength(1));
    });

    test('what cannot keep its place is told', () async {
      final host = _Host();
      final driver = await host.photo([
        _entity('1', content: 'duck'),
        _still('between', x: 45),
        _entity('2', content: 'duck', x: 50),
      ]);
      expect((await driver.finish())!.motionLoss, MotionLoss.order);
    });

    test('an emoji in a text: its letters are in the picture, its place '
        'is empty', () async {
      final host = _Host();
      final driver = await host.photo([_text('duck')]);
      final result = (await driver.finish())!;
      final motion = result.motion!;
      expect(result.motionLoss, isNull);
      expect(motion.above, isNull);
      final overlay = motion.overlays.single;
      expect(overlay.center.x, closeTo(40, 0.5));
      expect(overlay.center.y, closeTo(30, 0.5));
      final image = host.imageOf(motion.picture!.file);
      expect(image.at(29, 30), [255, 255, 255, 255]);
      expect(image.at(51, 30), [255, 255, 255, 255]);
      expect(image.at(42, 32)[2], isNot(128));
      // What stands for it has the first frame.
      expect(host.imageOf(result.stillFile!).at(42, 32), [0, 0, 128, 255]);
      expect(result.files.map((name) => name.value).toSet(), host.files);
    });

    test('a text over a sticker that moves is above it, without its own '
        'emoji', () async {
      final host = _Host();
      final driver = await host.photo([_entity('duck'), _text('duck')]);
      final result = (await driver.finish())!;
      expect(result.motionLoss, isNull);
      expect(result.motion!.overlays, hasLength(2));
      final above = host.imageOf(result.motion!.above!);
      List<int> at(double x, double y) =>
          above.at(x * above.size.width ~/ 80, y * above.size.height ~/ 60);
      expect(at(29, 30), [255, 255, 255, 255]);
      expect(at(42, 32)[3], 0);
    });

    test('a framed text over a sticker that moves cannot have both', () async {
      final host = _Host();
      final driver = await host.photo([
        _entity('duck'),
        _text('duck', style: EntityTextStyle.filled),
      ]);
      final result = (await driver.finish())!;
      expect(result.motionLoss, MotionLoss.order);
      expect(result.motion!.above, isNull);
    });

    test('edited again it plays, and comes out the same', () async {
      final host = _Host();
      final first = (await (await host.photo([_entity('duck')])).finish())!;
      final again = await host.photo(const [], saved: first.encoded);
      expect(again.recipe, first.recipe);
      expect(again.session.preview!.motion.isHeld, isFalse);
      again.addShape();
      final second = (await again.finish())!;
      expect(second.motion!.overlays.single.period, const Duration(seconds: 1));
      // Each owns its files: the first may go.
      expect(second.files.intersection(first.files), isEmpty);
    });
  });

  group('stays a still', () {
    for (final (name, platform, output, photoMoves) in [
      ('on a desktop', EditPlatform.desktop, const OutputSpec(), true),
      ('in a browser', EditPlatform.web, const OutputSpec(), true),
      (
        'where it must keep its alpha',
        EditPlatform.android,
        const OutputSpec(format: StillFormat.webp, alpha: true),
        true,
      ),
      (
        'where the brief wants a still',
        EditPlatform.android,
        const OutputSpec(),
        false,
      ),
    ]) {
      test('$name, which is told, and does not play', () async {
        final host = _Host();
        final driver = await host.photo(
          [_entity('duck')],
          platform: platform,
          brief: EditBrief(
            alwaysResult: true,
            tools: SessionDriver.photoTools,
            output: output,
            photoMoves: photoMoves,
          ),
        );
        expect(driver.session.preview!.motion.isHeld, isTrue);
        final result = (await driver.finish())!;
        expect(result.motion, isNull);
        expect(result.becomesVideo, isFalse);
        expect(result.motionLoss, MotionLoss.still);
        expect(host.imageOf(result.stillFile!).at(40, 30), [0, 0, 128, 255]);
        expect(host.files, hasLength(1));
      });
    }

    test('without a place for its files', () async {
      final host = _Host();
      final driver = await host.photo([
        _entity('duck'),
      ], files: FakeEditFiles());
      final result = (await driver.finish())!;
      expect(result.motion, isNull);
      expect(result.motionLoss, MotionLoss.still);
    });

    test('with an emoji in a text, which is told', () async {
      final host = _Host();
      final driver = await host.photo([
        _text('duck'),
      ], platform: EditPlatform.web);
      final result = (await driver.finish())!;
      expect((result.motion, result.motionLoss), (null, MotionLoss.still));
      expect(host.imageOf(result.stillFile!).at(42, 32), [0, 0, 128, 255]);
    });

    test('a text with stills only is as it was', () async {
      final host = _Host(const {});
      final driver = await host.photo([_text('dot')]);
      final result = (await driver.finish())!;
      expect((result.motion, result.motionLoss), (null, null));
      expect(host.files, hasLength(1));
      expect(host.imageOf(result.stillFile!).at(42, 32), [255, 0, 255, 255]);
    });

    test('and nothing is told when the host only has a still', () async {
      for (final platform in [EditPlatform.android, EditPlatform.web]) {
        final host = _Host(const {});
        final driver = await host.photo([
          _entity('a still'),
        ], platform: platform);
        final result = (await driver.finish())!;
        expect((result.motion, result.motionLoss), (null, null));
        expect(host.files, hasLength(1));
      }
    });
  });

  group('a video with something that moves', () {
    EditEntity$Host over(EditEntity$Host entity) => EditEntity$Host(
      id: entity.id,
      placement: EntityPlacement(
        center: SourcePoint(entity.placement.center.x, 540),
      ),
      content: entity.content,
      hint: entity.hint,
      baseSize: SourceSize(600, 600),
      animated: entity.animated,
    );

    test('has no picture of its own; the image is of what is below', () async {
      final host = _Host();
      final driver = await host.video([
        over(_still('below', x: 400)),
        over(_entity('duck', x: 960)),
        over(_still('above', x: 1300)),
      ]);
      final size = driver.session.video!.value.output.compression.size;
      final result = (await driver.finish())!;
      expect(result.becomesVideo, isFalse);
      expect(result.motion!.picture, isNull);

      final below = host.imageOf(result.overlay!);
      expect(below.at(400, 540), [255, 0, 255, 255]);
      expect(below.at(800, 540)[3], 0);
      expect(below.at(1300, 540)[3], 0);
      expect(host.imageOf(result.motion!.above!).at(1300, 540), [
        255,
        0,
        255,
        255,
      ]);
      final loop = host.loopOf(result.motion!.overlays.single).loop;
      expect(loop.size.width, closeTo(600 * size.width / 1920, 1));
      expect(loop.length, 30);
      expect(result.files.map((name) => name.value).toSet(), host.files);
    });

    test('in a text its letters are the image', () async {
      final host = _Host();
      final driver = await host.video([_text('duck')]);
      final result = (await driver.finish())!;
      expect(result.overlay, isNotNull);
      expect(result.motion!.picture, isNull);
      expect(result.motion!.above, isNull);
      expect(result.motion!.overlays, hasLength(1));
      expect(result.files.map((name) => name.value).toSet(), host.files);
    });

    test('alone it needs no image', () async {
      final host = _Host();
      final driver = await host.video([over(_entity('duck', x: 960))]);
      final result = (await driver.finish())!;
      expect(result.overlay, isNull);
      expect(result.motion!.above, isNull);
      expect(result.motion!.overlays, hasLength(1));
    });

    test('saved again and again, the loop is written once', () async {
      final host = _Host();
      final driver = await host.video([over(_entity('duck', x: 960))]);
      final first = await driver.session.save();
      final asked = host.duck.asked.length;
      driver.session.crop.mirror();
      final second = await driver.session.save();
      expect(second.motion!.overlays, first.motion!.overlays);
      // The first frame, to see its shape.
      expect(host.duck.asked.length - asked, lessThan(10));
      final done = (await driver.finish())!;
      expect(done.motion!.overlays, first.motion!.overlays);
    });
  });

  group('given up', () {
    // Its loop stops at a frame once the file is there, however fast the
    // machine draws the rest.
    _Host stopped() {
      late final _Host host;
      var isStopped = false;
      host = _Host({
        'duck': FakeMovingContent(
          paint: (_, _, _) {
            if (isStopped) return;
            isStopped = host.files.any((name) => name.contains('mpxf'));
            host.duck.hold = isStopped;
          },
        ),
      });
      return host;
    }

    test('it leaves nothing, and the user is where they were', () async {
      final host = stopped();
      final driver = await host.photo([_entity('duck')]);
      expect(driver.session.done(), isTrue);
      await SessionDriver.until(
        () => host.files.any((name) => name.contains('mpxf')),
      );
      expect(driver.session.cancelDone(), isTrue);
      host.duck
        ..hold = false
        ..release();
      await SessionDriver.until(() => host.files.isEmpty);
      expect(driver.session.value, isA<EditSessionState$Editing>());
      final result = (await driver.finish())!;
      expect(result.files.map((name) => name.value).toSet(), host.files);
    });

    test('by the host, it fails and leaves nothing', () async {
      final host = stopped();
      final driver = await host.photo([_entity('duck')]);
      expect(driver.session.done(), isTrue);
      await SessionDriver.until(
        () => host.files.any((name) => name.contains('mpxf')),
      );
      host.duck
        ..failure = StateError('no frame')
        ..hold = false
        ..release();
      final state = await driver.settled() as EditSessionState$Editing;
      expect(state.failure, isA<EditRenderFailed>());
      await SessionDriver.until(() => host.files.isEmpty);
    });
  });

  test('its progress only grows, to the end', () async {
    final host = _Host();
    final driver = await host.photo([_entity('duck')]);
    await driver.finish();
    final progress = [
      for (final state in driver.states)
        if (state case EditSessionState$Finishing(:final progress)) progress,
    ];
    expect(progress, [...progress]..sort());
    expect(progress.length, greaterThan(10));
  });
}

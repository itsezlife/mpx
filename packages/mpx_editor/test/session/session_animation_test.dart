import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import '../render/render_fixtures.dart';
import 'session_driver.dart';

/// A sticker of 20 x 20 in the middle of a picture of 80 x 60.
final _duck = EditEntity$Host(
  id: const EntityId('duck'),
  placement: EntityPlacement(center: SourcePoint(40, 30)),
  content: const HostContentKey('duck'),
  hint: HostContentHint.sticker,
  baseSize: SourceSize(20, 20),
  animated: true,
);

/// A host with a directory and an encoder that makes stickers of photos.
final class _Host {
  _Host({FakeMovingContent? content, this.hasEncoder = true})
    : duck = content ?? FakeMovingContent(),
      directory = Directory.systemTemp.createTempSync('session_animation_') {
    addTearDown(() => directory.deleteSync(recursive: true));
  }

  final FakeMovingContent duck;
  final Directory directory;
  final bool hasEncoder;

  /// The frames the encoder was given last, as they were.
  late FrameLoopFile frames;

  late final FakeAnimationEncoder encoder = FakeAnimationEncoder(
    read: (path) {
      final bytes = File(path).readAsBytesSync();
      frames = FrameLoopFile.read(bytes);
      return bytes;
    },
    write: (path, bytes) => File(path).writeAsBytesSync(bytes),
    isAvailable: hasEncoder,
  );

  Set<String> get files => {
    for (final file in directory.listSync()) file.uri.pathSegments.last,
  };

  String pathOf(RecipeAssetId name) => '${directory.path}/${name.value}';

  /// The colour at a place of frame [index], 0 to 1 each way.
  List<int> at(int index, double x, double y) {
    final size = frames.loop.size;
    return PixelImage(
      size: size,
      rgba: frames.pixelsOf(index),
    ).at((x * size.width).floor(), (y * size.height).floor());
  }

  Future<SessionDriver> sticker({
    List<EditEntity>? entities,
    CutoutPart? cutout,
    EditItem? item,
    EditPlatform platform = EditPlatform.android,
    AnimationEncoder? Function()? encoder,
    EditFiles? files,
  }) => SessionDriver.open(
    item: item,
    brief: EditPolicy.forEnvironment(
      EditEnvironment(
        platform: platform,
        width: EditWidthClass.narrow,
        input: EditInputClass.touch,
      ),
    ).briefFor(EditScenario.sticker, EditSourceKind.photo),
    platform: platform,
    files: files ?? EditFiles.directory(directory.path),
    encoder: files == null ? DiskEncoder() : null,
    animationEncoder: encoder == null ? this.encoder : encoder(),
    saved: Uint8List.fromList(
      const EditRecipeBytesCodec().encode(
        RenderFixtures.recipe(
          entities: EntitiesPart(entities ?? [_duck]),
          cutout: cutout,
        ),
      ),
    ),
    entityPicture: (key, maxSide) async =>
        key.value == 'duck' ? duck.picture() : null,
  );
}

void main() {
  group('a sticker with something that moves', () {
    test('is an animation with its transparency, within the limits', () async {
      final host = _Host();
      final driver = await host.sticker();
      expect(driver.session.preview!.motion.isHeld, isFalse);
      final result = (await driver.finish())!;

      expect(result.kind, EditResultKind.animation);
      expect(result.motionLoss, isNull);
      expect(result.motion, isNull);
      expect(result.becomesVideo, isFalse);
      final animation = result.animation!;
      expect(animation.format, AnimationFormat.webm);
      expect(animation.size, const MediaDimensions(512, 512));
      expect(animation.duration, const Duration(seconds: 1));
      expect(animation.frameRate, 30);
      expect(animation.byteSize, lessThanOrEqualTo(255 * 1024));
      expect(host.encoder.requests.single.spec.maxBytes, 255 * 1024);

      // The still is beside it, and nothing of the frames.
      expect(result.files.map((name) => name.value).toSet(), host.files);
      expect(host.files, hasLength(2));
      expect(result.animationFile!.value, endsWith('.webm'));

      // Every frame is that of its time, over the picture, in its corners.
      expect(host.frames.loop.length, 30);
      for (var index = 0; index < 30; index++) {
        expect(host.at(index, 0.5, 0.5), [index, 0, 128, 255]);
        expect(host.at(index, 0.005, 0.005), [0, 0, 0, 0]);
      }
      expect(host.at(7, 0.1, 0.5)[3], 255);
      expect(host.duck.open, lessThanOrEqualTo(1));
    });

    test('also where nothing can be laid over a video', () async {
      for (final platform in [EditPlatform.desktop, EditPlatform.web]) {
        final result = (await (await _Host().sticker(
          platform: platform,
        )).finish())!;
        expect(result.kind, EditResultKind.animation, reason: platform.name);
      }
    });

    for (final (millis, wanted) in [(200, 800), (700, 1400), (7000, 3000)]) {
      test('of $millis ms lasts $wanted ms', () async {
        final host = _Host(
          content: FakeMovingContent(duration: Duration(milliseconds: millis)),
        );
        final result = (await (await host.sticker()).finish())!;
        expect(result.animation!.duration, Duration(milliseconds: wanted));
      });
    }

    test('moves under a cutout, and what is cut stays away', () async {
      final host = _Host();
      final driver = await host.sticker(
        cutout: CutoutPart(
          strokes: [
            MaskStroke(
              mode: MaskMode.erase,
              size: 8,
              path: StrokePath([StrokePoint(20, 5), StrokePoint(20, 55)]),
            ),
          ],
        ),
      );
      expect(driver.session.preview!.motion.isHeld, isFalse);
      final result = (await driver.finish())!;
      expect(result.kind, EditResultKind.animation);
      for (final index in [0, 11, 29]) {
        expect(host.at(index, 0.5, 0.5), [index, 0, 128, 255]);
        // 20 of the picture's 80 is 10 of the crop's 60.
        expect(host.at(index, 10 / 60, 0.5)[3], 0);
      }
    });

    for (final cutout in [null, CutoutPart(outline: 0.2)]) {
      test('or an emoji that does in a text'
          '${cutout == null ? '' : ', under a cutout'}', () async {
        final host = _Host();
        final driver = await host.sticker(
          entities: [
            EditEntity$Text(
              id: const EntityId('text'),
              placement: EntityPlacement(center: SourcePoint(40, 30)),
              text: '*',
              style: EntityTextStyle.plain,
              color: const EditColor(0xFFFFFFFF),
              typeface: const TypefaceKey('default'),
              align: EntityTextAlign.center,
              size: 1 / 4,
              maxWidth: 70,
              pictures: [
                InlinePicture(
                  start: 0,
                  end: 1,
                  content: const HostContentKey('duck'),
                ),
              ],
            ),
          ],
          cutout: cutout,
        );
        final result = (await driver.finish())!;
        expect(result.kind, EditResultKind.animation);
        expect(result.motionLoss, isNull);
        for (final index in [0, 11, 29]) {
          expect(host.at(index, 0.5, 0.5), [index, 0, 128, 255]);
        }
      });
    }

    test('its outline follows it over a transparent picture', () async {
      final nothing = RenderFixtures.draw(RenderFixtures.size, (_) {});
      addTearDown(nothing.dispose);
      final host = _Host(
        content: FakeMovingContent(
          // The left half goes after half a second.
          paint: (canvas, size, index) {
            if (index < 15) return;
            canvas.drawRect(
              ui.Offset.zero & ui.Size(size.width / 2, size.height),
              ui.Paint()..blendMode = ui.BlendMode.clear,
            );
          },
        ),
      );
      final driver = await host.sticker(
        item: EditItem.photo(EditSource.image(nothing)),
        cutout: CutoutPart(outline: 1),
      );
      await driver.finish();
      // Its box begins at 20 of 60, the outline 2.2 before that.
      expect(host.at(3, 19 / 60, 0.5), [255, 255, 255, 255]);
      expect(host.at(20, 19 / 60, 0.5)[3], 0);
      expect(host.at(20, 29 / 60, 0.5), [255, 255, 255, 255]);
    });

    test('saved while the user goes on, each result has its own', () async {
      final host = _Host();
      final driver = await host.sticker();
      final first = await driver.session.save();
      final second = await driver.session.save();
      expect(first.kind, EditResultKind.animation);
      expect(first.files.intersection(second.files), isEmpty);
      expect(host.files, hasLength(4));
    });
  });

  group('is a still of the first frame, which is told,', () {
    Future<void> expectStill(
      _Host host,
      SessionDriver driver, {
      bool plays = false,
    }) async {
      expect(driver.session.preview!.motion.isHeld, !plays);
      final result = (await driver.finish())!;
      expect(result.kind, EditResultKind.still);
      expect(result.motionLoss, MotionLoss.still);
      expect((result.animationFile, result.animation), (null, null));
      expect(result.still!.format, StillFormat.webp);
      expect(result.files, {result.stillFile});
    }

    test('without an encoder', () async {
      final host = _Host();
      await expectStill(host, await host.sticker(encoder: () => null));
      expect(host.files, hasLength(1));
    });

    test('with one that has no library', () async {
      final host = _Host(hasEncoder: false);
      await expectStill(host, await host.sticker());
      expect(host.encoder.requests, isEmpty);
      expect(host.files, hasLength(1));
    });

    test('where there are no paths', () async {
      final host = _Host();
      await expectStill(host, await host.sticker(files: FakeEditFiles()));
    });

    test('when it does not fit', () async {
      final host = _Host();
      host.encoder.failure = const AnimationEncodeFailed(
        AnimationEncodeFailed.tooLarge,
      );
      await expectStill(host, await host.sticker(), plays: true);
      expect(host.files, hasLength(1));
    });

    test('when the encoder fails, which is reported', () async {
      final host = _Host();
      host.encoder.failure = const AnimationEncodeFailed(
        AnimationEncodeFailed.encoder,
      );
      final reported = <Object>[];
      final before = FlutterError.onError;
      FlutterError.onError = (details) => reported.add(details.exception);
      addTearDown(() => FlutterError.onError = before);
      await expectStill(host, await host.sticker(), plays: true);
      expect(reported, [host.encoder.failure]);
      expect(host.files, hasLength(1));
    });
  });

  test(
    'without anything that moves it is a still, and nothing is told',
    () async {
      final host = _Host();
      final result = (await (await host.sticker(entities: const [])).finish())!;
      expect(result.kind, EditResultKind.still);
      expect(result.motionLoss, isNull);
      expect(host.encoder.requests, isEmpty);
    },
  );

  group('given up', () {
    test('while it is encoded, it leaves nothing', () async {
      final host = _Host();
      final driver = await host.sticker();
      host.encoder.hold = true;
      expect(driver.session.done(), isTrue);
      await SessionDriver.until(() => host.encoder.requests.isNotEmpty);
      expect(driver.session.cancelDone(), isTrue);
      await SessionDriver.until(() => host.files.isEmpty);
      expect(driver.session.value, isA<EditSessionState$Editing>());
      host.encoder.hold = false;
      final result = (await driver.finish())!;
      expect(result.files.map((name) => name.value).toSet(), host.files);
    });

    test(
      'while a frame is waited for, the host has its picture back',
      () async {
        final host = _Host();
        final driver = await host.sticker();
        expect(driver.session.done(), isTrue);
        await SessionDriver.until(
          () => host.files.any((name) => name.contains('mpxf')),
        );
        host.duck.hold = true;
        await SessionDriver.until(() => host.duck.waiting > 0);
        driver.session.cancelDone();
        await SessionDriver.until(() => host.files.isEmpty);
        host.duck
          ..hold = false
          ..release();
        // The preview's own is still open.
        await SessionDriver.until(() => host.duck.open <= 1);
      },
    );

    test('by the host, it fails and leaves nothing', () async {
      final host = _Host();
      final driver = await host.sticker();
      expect(driver.session.done(), isTrue);
      await SessionDriver.until(
        () => host.files.any((name) => name.contains('mpxf')),
      );
      host.duck.failure = StateError('no frame');
      final state = await driver.settled() as EditSessionState$Editing;
      expect(state.failure, isA<EditRenderFailed>());
      await SessionDriver.until(() => host.files.isEmpty);
    });
  });

  test('its progress only grows, to the end', () async {
    final driver = await _Host().sticker();
    await driver.finish();
    final progress = [
      for (final state in driver.states)
        if (state case EditSessionState$Finishing(:final progress)) progress,
    ];
    expect(progress, [...progress]..sort());
    expect(progress.last, closeTo(1, 0.001));
    expect(progress.length, greaterThan(30));
  });
}

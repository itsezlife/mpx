import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import 'video_driver.dart';

void main() {
  group('mute', () {
    test('takes the choice of a cover away, and gives it back with the '
        'sound', () {
      final driver = VideoDriver(limits: const VideoEditLimits(hasCover: true));
      expect(driver.value.canCover, isTrue);
      driver.tools.toggleMute();
      expect(driver.value.canCover, isFalse);
      expect(driver.tools.openCover(), isNull);
      driver.tools.toggleMute();
      expect(driver.value.canCover, isTrue);
    });

    test('silences the video, one step a tap', () {
      final driver = VideoDriver();
      for (var tap = 0; tap < 3; tap++) {
        driver.tools.toggleMute();
      }
      expect(driver.surface.muted, isTrue);
      expect(driver.value.part, const VideoPart(muted: true));
      expect(driver.steps, 3);
    });

    test('is not the user\'s where the scenario or the source decides', () {
      final avatar = VideoDriver(
        limits: const VideoEditLimits(alwaysMuted: true),
      );
      expect(avatar.value.canMute, isFalse);
      expect(avatar.surface.muted, isTrue);
      avatar.tools.toggleMute();
      expect(avatar.value.part, const VideoPart(muted: true));

      final silent = VideoDriver(hasAudio: false)..tools.toggleMute();
      expect(silent.value.canMute, isFalse);
      expect(silent.value.part, isNull);
    });
  });

  group('quality', () {
    test('a step takes effect at once and makes no step of a history', () {
      final driver = VideoDriver();
      expect(driver.tools.openQuality(), isTrue);
      expect(driver.tools.openQuality(), isFalse);
      driver.tools.selectStep(CompressionPreset.side480);
      expect(driver.value.output.compression.size.width, 480);
      driver.tools.closeQuality();
      expect(driver.value.phase, const VideoEditPhase$Idle());
      expect(driver.events, isEmpty);
      expect(driver.value.part, isNull);
      expect(
        driver.tools.settingsOver(const ExportSettings(photoHd: true)),
        const ExportSettings(
          videoStep: CompressionPreset.side480,
          photoHd: true,
        ),
      );
    });

    test('not a step that is not offered, nor any while muted', () {
      final driver = VideoDriver(size: const MediaDimensions(1280, 720));
      driver.tools.selectStep(CompressionPreset.side1920);
      expect(driver.value.quality.step, CompressionPreset.side1280);
      driver.tools
        ..toggleMute()
        ..selectStep(CompressionPreset.side480);
      expect(driver.value.quality.step, CompressionPreset.side1280);
      expect(driver.tools.openQuality(), isFalse);
    });

    test('the last choice comes back, up to the cap', () async {
      final memory = FakeEditorMemory();
      VideoDriver(
        policy: VideoEditPolicy.$IOS,
        memory: memory,
      ).tools.selectStep(CompressionPreset.veryHigh);
      await pumpEventQueue();
      expect(memory.values, {'video.step': 'veryHigh'});
      final again = VideoDriver(policy: VideoEditPolicy.$IOS, memory: memory);
      await pumpEventQueue();
      expect(again.value.quality.step, CompressionPreset.veryHigh);

      final android = FakeEditorMemory();
      VideoDriver(memory: android).tools.selectStep(CompressionPreset.side1920);
      await pumpEventQueue();
      final capped = VideoDriver(memory: android);
      await pumpEventQueue();
      expect(capped.value.quality.step, CompressionPreset.side1280);
    });

    test(
      'Android keeps it per number of steps, and looks above for one',
      () async {
        final memory = FakeEditorMemory({
          'video.step.4': 'side480',
          'video.step.3': 'side854',
        });
        Future<CompressionPreset> stepOf(int longSide) async {
          final driver = VideoDriver(
            memory: memory,
            size: MediaDimensions(longSide, longSide * 9 ~/ 16),
          );
          await pumpEventQueue();
          return driver.value.quality.step;
        }

        expect(await stepOf(1920), CompressionPreset.side480);
        expect(await stepOf(1280), CompressionPreset.side854);
        expect(await stepOf(800), CompressionPreset.side854);
      },
    );

    test('a choice made before the memory answers stands', () async {
      final driver = VideoDriver(
        memory: FakeEditorMemory({'video.step.4': 'side480'}),
      )..tools.selectStep(CompressionPreset.side854);
      await pumpEventQueue();
      expect(driver.value.quality.step, CompressionPreset.side854);
    });

    test('a memory that fails is reported and changes nothing', () async {
      final recorder = RecordingDiagnostics.install();
      final driver = VideoDriver(
        memory: FakeEditorMemory()..failure = Exception('full'),
      );
      driver.tools.selectStep(CompressionPreset.side480);
      await pumpEventQueue();
      expect(recorder.events, hasLength(2));
      expect(
        recorder.events,
        everyElement(
          isMpxEvent(op: EditOp.memoryFailed, fields: {'what': 'quality'}),
        ),
      );
      expect(driver.value.quality.step, CompressionPreset.side480);
    });
  });

  group('play', () {
    test('a burst of taps plays and pauses, one for one', () {
      final driver = VideoDriver();
      final seen = [
        for (var tap = 0; tap < 3; tap++)
          (driver..tools.togglePlay()).tools.isPlaying,
      ];
      expect(seen, [true, false, true]);
      expect(driver.surface.state.value.playing, isTrue);
    });

    test('a held handle takes no tap, and tells what comes after it', () {
      final driver = VideoDriver(policy: VideoEditPolicy.$Desktop)
        ..tools.togglePlay();
      driver
        ..hold(60, 30)
        ..tools.togglePlay();
      expect(driver.surface.state.value.playing, isFalse);
      expect(driver.tools.isPlaying, isTrue);
      driver.tools.pointerUp(1);
      expect(driver.surface.state.value.playing, isTrue);
    });
  });

  group('the steps by name', () {
    List<(int, bool)> named(VideoDriver driver) => [
      for (final choice in driver.tools.stepChoices)
        (choice.side, choice.isWhole),
    ];

    test('are called as such a size is, and the last leaves it whole', () {
      expect(
        named(
          VideoDriver(
            policy: VideoEditPolicy.$Desktop,
            size: const MediaDimensions(1280, 720),
          ),
        ),
        [(270, false), (360, false), (480, false), (720, true)],
      );
    });

    test('that make the same after a crop are one', () {
      final driver = VideoDriver(policy: VideoEditPolicy.$Desktop)
        ..tools.setPicture(
          geometry: GeometryPart(
            center: SourcePoint(500, 500),
            size: SourceSize(800, 800),
          ),
        );
      expect(named(driver), [(480, false), (640, false), (800, true)]);
      expect(driver.tools.stepChoice, 2);
      driver.tools.selectStep(driver.value.quality.steps.last);
      expect(driver.tools.stepChoice, 2);
      driver.tools.selectStep(driver.value.quality.steps.first);
      expect(driver.tools.stepChoice, 0);
    });
  });

  group('the size', () {
    test('follows the trim, the sound and the crop as the export does', () {
      final driver = VideoDriver();
      int bytes() => driver.value.output.estimatedBytes!;
      expect(bytes(), (2600000 + 64000) * 60 ~/ 8);
      driver.drag(60, 30);
      expect(bytes(), (2600000 + 64000) * 30 ~/ 8);
      driver.tools.toggleMute();
      expect(bytes(), 2600000 * 30 ~/ 8);
      driver.tools.setPicture(
        geometry: GeometryPart.full(
          const MediaDimensions(1920, 1080),
        ).copyWith(size: SourceSize(540, 1080)),
      );
      expect(
        driver.value.output.compression.size,
        const MediaDimensions(540, 1080),
      );
      expect(bytes(), 1000000 * 30 ~/ 8);
    });

    test('copied while only the end is cut, encoded once the start is', () {
      final driver = VideoDriver(
        size: const MediaDimensions(1280, 720),
        bitrate: 2000000,
        sourceBytes: 18000000,
      )..drag(60, 30);
      expect(driver.value.output.estimatedBytes, 9000000);
      driver.tools.moveHandle(VideoHandle.start, VideoDriver.at(10));
      expect(driver.value.output.compression.passthrough, isFalse);
      expect(driver.value.output.estimatedBytes, (2000000 + 64000) * 20 ~/ 8);
      driver.tools
        ..moveHandle(VideoHandle.start, Duration.zero)
        ..setPicture(isDrawnOver: true);
      expect(driver.value.output.compression.passthrough, isFalse);
    });

    test('over the limit finishing is refused, with the numbers', () {
      // 19.98 MB as it opens; a tenth more counts, as an
      // encoder overshoots.
      const estimated = 19980000;
      VideoEditRefusal? refusal(int limit) => VideoDriver(
        limits: VideoEditLimits(uploadLimit: limit),
      ).value.refusal;
      expect(refusal(21979000), isNull);
      expect(
        refusal(21977000),
        const VideoEditRefusal$TooLarge(
          estimatedBytes: estimated,
          limit: 21977000,
        ),
      );
      final driver = VideoDriver(
        limits: const VideoEditLimits(uploadLimit: 11000000),
      )..drag(60, 30);
      expect(driver.value.refusal, isNull);
    });

    test('a copied video is held to the limit as estimated', () {
      VideoDriver copied(int? limit) => VideoDriver(
        size: const MediaDimensions(1280, 720),
        bitrate: 2000000,
        limits: VideoEditLimits(uploadLimit: limit),
      );
      final output = copied(null).value.output;
      expect(output.compression.passthrough, isTrue);
      final bytes = output.estimatedBytes!;
      expect(copied(bytes).value.refusal, isNull);
      expect(copied(bytes - 1).value.refusal, isA<VideoEditRefusal$TooLarge>());
    });

    test('a held handle and an open cover refuse too, without a word', () {
      final driver = VideoDriver(limits: const VideoEditLimits(hasCover: true))
        ..hold(60, 30);
      expect(driver.value.refusal, const VideoEditRefusal$Busy());
      driver.tools.pointerUp(1);
      expect(driver.value.refusal, isNull);
      driver.tools.openCover();
      expect(driver.value.refusal, const VideoEditRefusal$Busy());
    });
  });

  group('cover', () {
    VideoDriver covered({VideoPart? part}) => VideoDriver(
      limits: const VideoEditLimits(hasCover: true),
      part: part ?? VideoPart(trim: VideoDriver.trim(10, 40)),
    );

    test('a burst of taps opens one picker', () {
      final driver = covered();
      final opened = [
        for (var tap = 0; tap < 3; tap++) driver.tools.openCover(),
      ];
      expect(opened.nonNulls, hasLength(1));
      expect(driver.value.phase, const VideoEditPhase$PickingCover());
    });

    test('its strip covers the kept part, and the frame shows', () async {
      final driver = covered()..surface.play();
      final picker = driver.tools.openCover()!..layout(VideoDriver.track);
      expect(driver.surface.state.value.playing, isFalse);
      expect(picker.value.time, VideoDriver.at(10));
      await pumpEventQueue();
      expect(picker.strip.value!.window, VideoDriver.trim(10, 40));

      // 20 logical pixels are a second here.
      picker
        ..pointerDown(1, 300)
        ..confirm()
        ..pointerMove(1, 400);
      expect(picker.pointerDown(2, 500), isFalse);
      expect(driver.value.phase, const VideoEditPhase$PickingCover());
      picker.pointerUp(1);
      expect(picker.value.time, VideoDriver.at(25));
      expect(picker.handleX, 400);
      expect(driver.surface.position, VideoDriver.at(25));

      picker.confirm();
      expect(driver.value.part!.cover, VideoCover.frame(VideoDriver.at(25)));
      expect(driver.steps, 1);
      expect(driver.surface.state.value.playing, isFalse);
      expect(driver.surface.position, VideoDriver.at(10));
      await pumpEventQueue();
      expect(driver.tools.still.value!.time, VideoDriver.at(25));

      picker
        ..moveTo(VideoDriver.at(30))
        ..confirm()
        ..cancel();
      expect(driver.steps, 1);
    });

    test('a history that moves closes it, and the video is where it was', () {
      final driver = covered()..surface.play();
      final picker = driver.tools.openCover()!..moveTo(VideoDriver.at(30));
      driver.tools.restore(null);
      picker.confirm();
      expect(driver.value.part, isNull);
      expect(driver.surface.state.value.playing, isFalse);
      expect(driver.surface.position, VideoDriver.at(10));
    });

    test('cancelled leaves everything as it was', () {
      final driver = covered();
      driver.tools.openCover()!
        ..moveTo(VideoDriver.at(30))
        ..cancel();
      expect(driver.value.part!.cover, isNull);
      expect(driver.events, isEmpty);
      expect(driver.value.phase, const VideoEditPhase$Idle());
    });

    test('a frame the trim cuts off moves to the last that stays', () async {
      final driver = covered(
        part: VideoPart(cover: VideoCover.frame(VideoDriver.at(30))),
      )..drag(60, 20);
      expect(driver.value.part!.cover, VideoCover.frame(VideoDriver.at(19.96)));
      await pumpEventQueue();
      expect(driver.tools.still.value!.time, VideoDriver.at(19.96));
    });

    test('a picture of the host\'s: asked once, and null picks none', () async {
      final driver = covered();
      final picker = driver.tools.openCover()!;
      final answer = Completer<RecipeAssetId?>();
      var asked = 0;
      Future<RecipeAssetId?> pick() {
        asked++;
        return answer.future;
      }

      unawaited(picker.pickImage(pick));
      unawaited(picker.pickImage(pick));
      picker.confirm();
      expect(asked, 1);
      expect(picker.value.isPickingImage, isTrue);
      answer.complete(RecipeAssetId('cover.jpg'));
      await pumpEventQueue();
      expect(
        driver.value.part!.cover,
        VideoCover.image(RecipeAssetId('cover.jpg')),
      );
      expect(driver.tools.still.value, isNull);

      final again = driver.tools.openCover()!;
      await again.pickImage(() async => null);
      expect(driver.value.phase, const VideoEditPhase$PickingCover());
      await expectLater(
        again.pickImage(() async => throw Exception('no access')),
        throwsException,
      );
      expect(again.value.isPickingImage, isFalse);
    });

    test('an answer after the picker is closed changes nothing', () async {
      final driver = covered();
      final picker = driver.tools.openCover()!;
      final answer = Completer<RecipeAssetId?>();
      unawaited(picker.pickImage(() => answer.future));
      picker.cancel();
      answer.complete(RecipeAssetId('cover.jpg'));
      await pumpEventQueue();
      expect(driver.value.part!.cover, isNull);
    });

    test('a picture is cut about its centre to the video\'s shape', () {
      final geometry = covered().tools.coverGeometryOf(
        const MediaDimensions(1000, 1000),
      );
      expect(geometry.center, SourcePoint(500, 500));
      expect(geometry.size.width, 1000);
      expect(geometry.size.height, closeTo(562.5, 1 / 16));
    });

    test('taken away again', () {
      final driver = covered(
        part: VideoPart(cover: VideoCover.frame(VideoDriver.at(30))),
      )..tools.removeCover();
      expect(driver.events, [const VideoEditEvent$Step(null)]);
    });
  });

  group('the still an avatar opens on', () {
    VideoDriver avatar() => VideoDriver(
      limits: const VideoEditLimits(
        maxDuration: Duration(milliseconds: 9600),
        alwaysMuted: true,
        hasAvatarStart: true,
      ),
    );

    test('follows the play handle and is read when it is let go', () async {
      final driver = avatar()..hold(4, 6);
      expect(driver.value.part!.avatarStart, VideoDriver.at(6));
      expect(driver.tools.still.value, isNull);
      driver.tools.pointerUp(1);
      await pumpEventQueue();
      expect(driver.tools.still.value!.time, VideoDriver.at(6));
      expect(driver.steps, 1);
    });

    test('only the last of two is read to its end', () async {
      final driver = avatar();
      driver.surface.frames.hold = true;
      driver.tools
        ..moveHandle(VideoHandle.play, VideoDriver.at(2))
        ..moveHandle(VideoHandle.play, VideoDriver.at(6));
      driver.surface.frames.answerHeld();
      await pumpEventQueue();
      expect(driver.tools.still.value!.time, VideoDriver.at(6));
    });

    test(
      'a frame that cannot be read is told, and the choice stands',
      () async {
        final driver = avatar();
        driver.surface.frames.failure = const VideoFrameFailed('unreadable');
        driver.tools.moveHandle(VideoHandle.play, VideoDriver.at(6));
        await pumpEventQueue();
        expect(
          driver.events.last,
          const VideoEditEvent$StillFailed('unreadable'),
        );
        expect(driver.value.part!.avatarStart, VideoDriver.at(6));
      },
    );

    test('there is none elsewhere', () {
      final driver = VideoDriver()..drag(4, 6);
      expect(driver.value.part, isNull);
    });
  });

  group('from outside', () {
    test('a part from a history is taken at once, without a step', () {
      final driver = VideoDriver()..hold(60, 30);
      driver.tools.restore(
        VideoPart(trim: VideoDriver.trim(5, 20), muted: true),
      );
      expect(driver.range, (5, 20));
      expect(driver.surface.loop, VideoDriver.trim(5, 20));
      expect(driver.surface.muted, isTrue);
      expect(driver.value.phase, const VideoEditPhase$Idle());
      expect(driver.events, isEmpty);
      driver.tools.restore(null);
      expect(driver.value.part, isNull);
      expect(driver.surface.loop, isNull);
    });

    test('a part outside the limits is brought inside them', () {
      final driver = VideoDriver(
        limits: const VideoEditLimits(
          minDuration: Duration(milliseconds: 800),
          maxDuration: Duration(seconds: 3),
        ),
        part: VideoPart(trim: VideoDriver.trim(20, 40)),
      );
      expect(driver.range, (20, 23));
      driver.tools.restore(VideoPart(trim: VideoDriver.trim(59.9, 60)));
      expect(driver.range, (59.2, 60));
    });

    test('a better description changes the steps and keeps the edit', () {
      final driver = VideoDriver()..drag(60, 30);
      driver.tools.describe(
        const SourceVideo(
          dimensions: MediaDimensions(1280, 720),
          duration: Duration(milliseconds: 59900),
          codec: SourceCodec.h264,
          videoBitrate: 2000000,
        ),
        sourceBytes: 5990000,
      );
      expect(driver.value.quality.steps, hasLength(3));
      expect(driver.range, (0, 30));
      expect(driver.value.output.estimatedBytes, 3000000);
      expect(driver.steps, 1);
    });

    test('a video without a length is refused', () {
      expect(() => VideoDriver(duration: Duration.zero), throwsArgumentError);
    });

    test('nothing answers after the end', () async {
      final driver = VideoDriver(
        policy: VideoEditPolicy.$IOS,
        memory: FakeEditorMemory({'video.step': 'low'}),
        part: VideoPart(cover: VideoCover.frame(VideoDriver.at(30))),
      )..hold(60, 30);
      driver.tools.dispose();
      driver.timers.elapse(const Duration(seconds: 1));
      await pumpEventQueue();
      expect(driver.timers.pending, 0);
      expect(driver.surface.seeks, [VideoDriver.at(30)]);
    });
  });
}

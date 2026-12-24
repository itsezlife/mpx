import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_capture/src/platform/capture_channel.dart';
import 'package:mpx_core/mpx_core.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const size = MediaDimensions(1280, 720);
  const events = MethodChannel('dev.mpx.capture/events');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> compressions;

  setUp(() {
    compressions = [];
    messenger
      ..setMockMethodCallHandler(events, (_) async => null)
      ..setMockMethodCallHandler(CaptureChannel.methods, (call) async {
        switch (call.method) {
          case 'probe':
            return {
              'width': 1280,
              'height': 720,
              'durationUs': 2000000,
              'codec': 'h264',
              'videoBitrate': 4000000,
              'frameRate': 30.0,
              'hasAudio': true,
            };
          case 'compress':
            compressions.add(call);
        }
        return null;
      });
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger
      ..setMockMethodCallHandler(events, null)
      ..setMockMethodCallHandler(CaptureChannel.methods, null);
  });

  CaptureJob start({bool edited = true, AdjustPart? adjust}) =>
      const PlatformTranscoder().compress(
        TranscodeRequest(
          sourcePath: '/in.mp4',
          outputPath: '/out.mp4',
          preset: CompressionPreset.low,
          edits: PreparationEdits(
            recipe: EditRecipe(
              source: const RecipeSource(size),
              geometry: edited
                  ? GeometryPart.full(size).copyWith(quarterTurns: 1)
                  : null,
              adjust: adjust,
            ),
            directory: '/edits',
          ),
        ),
      );

  for (final platform in [
    TargetPlatform.android,
    TargetPlatform.iOS,
    TargetPlatform.macOS,
  ]) {
    test('sends the plan and the paths on $platform', () async {
      debugDefaultTargetPlatformOverride = platform;
      final job = start();
      await pumpEventQueue();
      expect(
        compressions.single.arguments,
        allOf(
          containsPair('source', '/in.mp4'),
          containsPair('output', '/out.mp4'),
          containsPair('width', 360),
          containsPair('height', 640),
          containsPair('quarterTurns', 1),
          containsPair('edited', true),
        ),
      );
      await job.cancel();
    });
  }

  for (final platform in [
    TargetPlatform.android,
    TargetPlatform.iOS,
    TargetPlatform.macOS,
  ]) {
    test('sends colour changes on $platform', () async {
      debugDefaultTargetPlatformOverride = platform;
      final adjust = AdjustPart(values: const {AdjustTool.warmth: 0.5});
      final job = start(edited: false, adjust: adjust);
      await pumpEventQueue();
      expect(
        compressions.single.arguments,
        containsPair('tone', VideoTone.of(adjust)!.values),
      );
      await job.cancel();
    });
  }

  for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
    test('refuses an edited video on $platform before it starts', () async {
      debugDefaultTargetPlatformOverride = platform;
      await expectLater(
        start().output,
        throwsA(
          isA<CaptureFailed>().having(
            (error) => error.code,
            'code',
            PreparationFailed.unsupportedEdits,
          ),
        ),
      );
      expect(compressions, isEmpty);
    });
  }

  test(
    'edits that change nothing are compressed where none are applied',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      final job = start(edited: false);
      await pumpEventQueue();
      expect(compressions.single.arguments, containsPair('edited', false));
      await job.cancel();
    },
  );

  EditMotion motion({MotionPicture? picture}) => EditMotion(
    overlays: [
      MovingOverlay(
        loop: RecipeAssetId('a.mpxf'),
        period: const Duration(seconds: 1),
        frameRate: 30,
        center: SourcePoint(10, 10),
        size: SourceSize(10, 10),
      ),
    ],
    picture: picture,
  );

  CaptureJob move({MotionPicture? picture}) =>
      const PlatformTranscoder().compress(
        TranscodeRequest(
          sourcePath: '/in.mp4',
          outputPath: '/out.mp4',
          preset: null,
          edits: PreparationEdits(
            recipe: EditRecipe(source: const RecipeSource(size)),
            motion: motion(picture: picture),
            directory: '/edits',
          ),
        ),
      );

  test('sends what moves', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final job = move();
    await pumpEventQueue();
    final moving = (compressions.single.arguments as Map)['moving'] as List;
    expect(moving.single, containsPair('path', '/edits/a.mpxf'));
    await job.cancel();
  });

  test('a photo that becomes a video is not probed', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    var probes = 0;
    messenger.setMockMethodCallHandler(CaptureChannel.methods, (call) async {
      if (call.method == 'probe') probes++;
      if (call.method == 'compress') compressions.add(call);
      return null;
    });
    final job = move(
      picture: MotionPicture(
        file: RecipeAssetId('photo.jpg'),
        size: size,
        duration: const Duration(seconds: 3),
      ),
    );
    await pumpEventQueue();
    expect(probes, 0);
    expect(
      compressions.single.arguments,
      allOf(
        containsPair('picture', '/edits/photo.jpg'),
        containsPair('durationUs', 3000000),
      ),
    );
    await job.cancel();
  });

  test('refuses to encode what the platform says it cannot', () async {
    messenger.setMockMethodCallHandler(CaptureChannel.methods, (call) async {
      if (call.method == 'compress') compressions.add(call);
      return {
        'width': 1280,
        'height': 720,
        'durationUs': 2000000,
        'codec': 'hevc',
        'encodable': false,
      };
    });
    final job = start();
    await expectLater(
      job.output,
      throwsA(
        isA<CaptureFailed>().having(
          (error) => error.code,
          'code',
          PreparationFailed.unsupported,
        ),
      ),
    );
    expect(compressions, isEmpty);
  });

  test('says which file of the edits was the matter', () async {
    for (final (code, expected) in [
      ('damagedFile', PreparationFailed.damagedFile),
      ('missingFile', PreparationFailed.missingFile),
      ('unsupported', PreparationFailed.unsupported),
      ('failed', 'unreadable'),
      ('something else', 'unreadable'),
    ]) {
      expect(
        CaptureChannel.exceptionOf(code, 'why'),
        isA<CaptureFailed>().having((error) => error.code, 'code', expected),
      );
    }
  });
}

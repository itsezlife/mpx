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

  test('refuses what moves while no platform draws it', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final job = const PlatformTranscoder().compress(
      TranscodeRequest(
        sourcePath: '/in.mp4',
        outputPath: '/out.mp4',
        preset: null,
        edits: PreparationEdits(
          recipe: EditRecipe(source: const RecipeSource(size)),
          motion: EditMotion(
            overlays: [
              MovingOverlay(
                loop: RecipeAssetId('a.mpxf'),
                period: const Duration(seconds: 1),
                frameRate: 30,
                center: SourcePoint(10, 10),
                size: SourceSize(10, 10),
              ),
            ],
          ),
          directory: '/edits',
        ),
      ),
    );
    await expectLater(
      job.output,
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

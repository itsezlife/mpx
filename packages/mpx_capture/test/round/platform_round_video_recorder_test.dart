import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_core/mpx_core.dart';

/// What the recorder makes of the native side's answers. The side itself runs
/// in the example's `round_facts_test.dart`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const methods = MethodChannel('dev.mpx.capture/methods');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const recorder = PlatformRoundVideoRecorder();

  void answers(Object? Function(String method) answer) {
    messenger.setMockMethodCallHandler(
      methods,
      (call) async => answer(call.method),
    );
    addTearDown(() => messenger.setMockMethodCallHandler(methods, null));
  }

  test('reads the question and the cameras', () async {
    answers(
      (method) => switch (method) {
        'roundAsks' => true,
        'roundCameras' => ['front', 'back'],
        _ => fail(method),
      },
    );
    expect(await recorder.wouldAsk(), isTrue);
    expect(await recorder.listCameras(), {
      CameraFacing.back,
      CameraFacing.front,
    });
  });

  for (final (what, answer) in [
    ('without a native side', null),
    ('where it does not tell', (String _) => null),
    ('where it fails', (String _) => throw PlatformException(code: 'failed')),
  ]) {
    test('nothing is known $what', () async {
      if (answer != null) answers(answer);
      expect(await recorder.wouldAsk(), isNull);
      expect(await recorder.listCameras(), isNull);
    });
  }

  test('the camera, its light and its change', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(methods, (call) async {
      calls.add(call);
      return switch (call.method) {
        'roundStart' => {
          'textureId': 5,
          'previewWidth': 480,
          'previewHeight': 480,
          'camera': 'front',
          'hasTorch': false,
          'largestZoom': 4.0,
        },
        'roundSwitchCamera' => {
          'camera': 'back',
          'hasTorch': true,
          'largestZoom': 10.0,
        },
        'roundTorch' => (call.arguments as Map<Object?, Object?>)['on'],
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(methods, null));
    final events = <MpxEvent>[];
    MpxDiagnostics.current = MpxDiagnostics.onEvent(
      events.add,
      minLevel: MpxEventLevel.debug,
    );
    addTearDown(() => MpxDiagnostics.current = const MpxDiagnostics.silent());

    final recording = await recorder.start(
      outputPath: 'round.mp4',
      config: const RoundVideoConfig(change: RoundCameraChange.crossFade),
    );
    final job =
        (calls.single.arguments as Map<Object?, Object?>)['job']! as int;
    expect(calls.single.arguments, {
      'job': job,
      'output': 'round.mp4',
      'side': 384,
      'videoBitrate': 1000000,
      'frameRate': 30,
      'audioBitrate': 64000,
      'maxDurationUs': 60000000,
      'camera': 'front',
      'mirrorsFront': true,
      'holdsPictureMs': 5000,
      'longestBlackMs': 600,
      'keepsBothOpen': true,
      'changeBlur': 0,
      'shortestRevealMs': 200,
      'longestRevealMs': 200,
      'mixShare': 1,
    });
    expect(recording.hasTorch, isFalse);
    expect(await recording.setTorch(on: true), isFalse);
    expect(calls, hasLength(1), reason: 'there is none to ask for');
    expect(await recording.switchCamera(), CameraFacing.back);
    expect(recording.hasTorch, isTrue);
    expect(recording.largestZoom, 10);
    await recording.setZoom(2.5, over: const Duration(milliseconds: 350));
    expect(calls.last.method, 'roundZoom');
    expect(calls.last.arguments, {'job': job, 'ratio': 2.5, 'overMs': 350});
    expect(await recording.setTorch(on: true), isTrue);

    await messenger.handlePlatformMessage(
      'dev.mpx.capture/events',
      const StandardMethodCodec().encodeSuccessEnvelope({
        'job': job,
        'type': 'roundChanged',
        'camera': 'back',
        'path': 'next',
        'waitedMs': 412,
        'blackMs': 166,
        'drawnFrames': 18,
        'longestGapMs': 34,
      }),
      (_) {},
    );
    expect(events.single.op.name, 'cameraChanged');
    expect(events.single.fields, {
      'camera': 'back',
      'path': 'next',
      'waitedMs': 412,
      'blackMs': 166,
      'drawnFrames': 18,
      'longestGapMs': 34,
    });

    await messenger.handlePlatformMessage(
      'dev.mpx.capture/events',
      const StandardMethodCodec().encodeSuccessEnvelope({
        'job': job,
        'type': 'done',
        'path': 'round.mp4',
        'size': 3,
        'durationUs': 1000000,
        'width': 384,
        'height': 384,
        'headerRewritten': true,
        'fraction': 1.0,
        'cover': Uint8List.fromList([1, 2]),
      }),
      (_) {},
    );
    expect((await recording.job.output).cover, [1, 2]);
    expect(await recording.setTorch(on: true), isFalse);
  });
}

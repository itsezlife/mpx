import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';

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
}

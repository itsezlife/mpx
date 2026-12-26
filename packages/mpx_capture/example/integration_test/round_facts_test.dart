import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_capture/mpx_capture.dart';

/// What the platform knows of a round video before a camera is open. It asks
/// the person for nothing and opens nothing, so it runs without access.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('says whether it would ask, and which cameras there are', () async {
    const recorder = PlatformRoundVideoRecorder();
    for (var look = 0; look < 3; look++) {
      final watch = Stopwatch()..start();
      final asks = await recorder.wouldAsk();
      final asked = watch.elapsedMicroseconds;
      final cameras = await recorder.listCameras();
      debugPrint(
        'would ask: $asks in $asked us; '
        '$cameras in ${watch.elapsedMicroseconds - asked} us',
      );
      expect(asks, isNotNull);
      expect(cameras, isNotNull);
    }
  });
}

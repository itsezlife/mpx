import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

void main() {
  group('FakeRaiseDetector', () {
    RaiseDetectorContract.run(() {
      final detector = FakeRaiseDetector();
      return RaiseDetectorHarness(
        detector: detector,
        raise: detector.raise,
        lower: detector.lower,
      );
    });
  });

  for (final policy in [RaisePolicy.android, RaisePolicy.ios]) {
    group(
      policy == RaisePolicy.ios
          ? 'PolicyRaiseDetector on iOS'
          : 'PolicyRaiseDetector on Android',
      () => RaiseDetectorContract.run(() {
        final sensors = FakeEarSensors();
        return RaiseDetectorHarness(
          detector: PolicyRaiseDetector(sensors: sensors, policy: policy),
          raise: () async {
            sensors.holdUpright();
            await pumpEventQueue();
            sensors.setNear(near: true);
          },
          lower: () => sensors
            ..setNear(near: false)
            ..layDown(),
        );
      }),
    );
  }
}

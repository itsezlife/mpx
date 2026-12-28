import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_cues/mpx_cues.dart';
import 'package:mpx_cues_example/haptic_samples.dart';

/// Every haptic, one after another, for whoever holds the device: the screen
/// and the log say which one comes. It checks nothing by itself, so it runs
/// only when asked for with `--dart-define=HAPTICS_BY_HAND=true`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  const byHand = bool.fromEnvironment('HAPTICS_BY_HAND');

  Future<void> sleep(int seconds) => Future.delayed(Duration(seconds: seconds));

  void show(String text) {
    debugPrint('HAPTICS $text');
    runApp(
      ColoredBox(
        color: const Color(0xFFFFFFFF),
        child: Center(
          child: Text(
            text,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF000000), fontSize: 24),
          ),
        ),
      ),
    );
  }

  test(
    'felt by hand',
    timeout: const Timeout(Duration(minutes: 5)),
    skip: !byHand,
    () async {
      final haptics = PlatformHapticPlayer.forPlatform();
      show('Hold the device.\nPatterns here: ${haptics.patternSupport.name}');
      await sleep(5);
      for (final MapEntry(key: what, value: pattern) in hapticSamples.entries) {
        for (final time in ['first', 'second']) {
          show('$what\n($time time)');
          await sleep(1);
          haptics.playPattern(pattern);
          await sleep(3);
        }
      }
      for (final kind in HapticKind.values) {
        show(kind.name);
        await sleep(1);
        haptics.play(kind);
        await sleep(1);
      }
      show('Done');
    },
  );
}

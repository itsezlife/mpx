import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

/// The arbiter's way from a system event to a silent player, measured on this
/// device; see the README. Nothing is heard: the output runs muted. The screen
/// says how far it is, for whoever holds the device.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  const byHand = bool.fromEnvironment('SOUND_BY_HAND');
  const patience = Duration(seconds: 60);
  final policy = SoundPolicies.of(switch (defaultTargetPlatform) {
    TargetPlatform.android => SoundPlatform.android,
    // The desktop's preset pauses for no event; the way is the same.
    _ => SoundPlatform.ios,
  });

  Future<SoundMeasurement?> start() async {
    final probe = SoundProbe();
    if (!await probe.isThere) {
      markTestSkipped('no probe on this platform');
      return null;
    }
    final measurement = SoundMeasurement(probe: probe, policy: policy);
    addTearDown(measurement.dispose);
    return measurement;
  }

  void show(String text) => runApp(
    ColoredBox(
      color: const Color(0xFFFFFFFF),
      child: Center(
        child: Text(
          text,
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFF000000), fontSize: 20),
        ),
      ),
    ),
  );

  for (final run in ['first', 'second']) {
    test('$run run', timeout: const Timeout(Duration(minutes: 10)), () async {
      final measurement = await start();
      if (measurement == null) return;
      final report = await measurement.run(
        onStep: (step, of) => show(
          'Measuring sound, muted.\nThe $run run of two, step $step of $of',
        ),
      );
      debugPrint('SOUND $run run, ${kDebugMode ? 'debug' : 'profile'} build');
      '$report'.split('\n').forEach(debugPrint);
    }, skip: byHand);
  }

  // Null is an answer here: nobody made the event.
  for (final (event, what) in [
    (SoundSystemEvent.interruption, 'let something interrupt the app'),
    (SoundSystemEvent.outputGone, 'pull the headset out'),
  ]) {
    test(
      'by hand: ${event.name}',
      timeout: const Timeout(Duration(minutes: 2)),
      () async {
        final measurement = await start();
        if (measurement == null) return;
        debugPrint('SOUND now $what, within ${patience.inSeconds} s');
        show('Now $what, within ${patience.inSeconds} s');
        final trip = await measurement.realTrip(event, patience);
        debugPrint(
          trip == null
              ? 'SOUND ${event.name}: none came'
              : 'SOUND ${event.name}: paused after ${trip.paused}, '
                    'last sound after ${trip.silent}',
        );
      },
      skip: !byHand,
    );
  }

  test(
    'by hand: focus from the background',
    timeout: const Timeout(Duration(minutes: 2)),
    () async {
      debugPrint('SOUND now go to the home screen, within 60 s');
      show('Now go to the home screen, within 60 s');
      final answer = await SoundProbe().channel.invokeMethod<String>(
        'background',
      );
      debugPrint('SOUND focus from the background: ${answer ?? 'not left'}');
    },
    skip: !byHand || defaultTargetPlatform != TargetPlatform.android,
  );
}

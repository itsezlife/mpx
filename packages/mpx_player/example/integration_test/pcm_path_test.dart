import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';

import 'pcm_path_suite.dart';

/// The PCM path measured on this device; see the README.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  PcmPathSuite.run();

  test(
    'the path leaves the audio session to the arbiter',
    () async {
      const probe = MethodChannel('dev.mpx.sound_probe');
      Future<Map<String, Object?>?> session() =>
          probe.invokeMapMethod<String, Object?>('session');

      final arbiter = PolicySoundArbiter(
        policy: SoundPolicies.ios,
        hands: AppleSoundHands(),
      );
      addTearDown(arbiter.dispose);
      final handle = arbiter.file(const SoundClaim(SoundKind.voiceMessage));
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(handle.verdict, const SoundVerdict.goOn());
      final before = await session();
      final player = await PcmPathSuite.open();
      player.play();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(player.position, greaterThan(0));
      expect(await session(), before);
      player.release();
      await player.dispose();
      expect(await session(), before);
      debugPrint('PCM session, untouched: $before');

      // The last one leaves: the session can be turned off, nothing holds it.
      handle.dispose();
      await Future<void>.delayed(const Duration(seconds: 2));
      expect((await session())!['category'], 'AVAudioSessionCategoryAmbient');
    },
    skip: defaultTargetPlatform != TargetPlatform.iOS,
  );
}

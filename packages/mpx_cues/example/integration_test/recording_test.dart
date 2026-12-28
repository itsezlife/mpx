import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_cues/mpx_cues.dart';

const _tick = SampleSource.asset('assets/tick.wav');

/// Samples and haptics beside a recording's claim, in the real audio session
/// of iOS. No microphone is opened.
///
/// In a file of its own: on a simulator whose Mac does not answer for its
/// microphone, the session of a recording never comes on once anything has
/// sounded, whoever played it.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('dev.mpx.cues_probe');
  final isIOS = defaultTargetPlatform == TargetPlatform.iOS;
  late PolicySoundArbiter arbiter;

  setUp(() async {
    arbiter = PolicySoundArbiter(
      policy: SoundPolicies.ios,
      hands: AppleSoundHands(),
    );
    await Future<void>.delayed(const Duration(milliseconds: 200));
  });
  tearDown(() => arbiter.dispose());

  Future<SoundHandle> record() async {
    final starts = Completer<void>();
    final recording = arbiter.file(
      const SoundClaim(SoundKind.voiceRecording),
      onVerdict: (_) => starts.complete(),
    );
    await starts.future.timeout(const Duration(seconds: 3));
    expect(recording.verdict, isA<SoundVerdict$GoOn>());
    return recording;
  }

  test(
    'the session of a recording lets no haptic through, and the player '
    'asks for none',
    skip: !isIOS,
    () async {
      final haptics = PlatformHapticPlayer.forPlatform(arbiter: arbiter);
      expect(haptics, isA<PolicyHapticPlayer>());
      final recording = await record();
      final session = (await channel.invokeMapMethod<String, Object?>(
        'session',
      ))!;
      expect(session['category'], 'AVAudioSessionCategoryPlayAndRecord');
      expect(session['allowsHaptics'], isFalse);
      expect(arbiter.microphoneRecords, isTrue);
      recording.dispose();
      expect(arbiter.microphoneRecords, isFalse);
    },
  );

  for (final (name, wait) in [
    ('beside a loaded sample', null),
    ('after a sample', 400),
    ('as a sample sounds', 20),
  ]) {
    test('a recording starts $name', skip: !isIOS, () async {
      final player = PolicySamplePlayer(
        arbiter: arbiter,
        hands: PlatformSampleHands.forPlatform()!,
        policy: SamplePolicies.ios,
      );
      addTearDown(player.dispose);
      await player.load(_tick);
      if (wait != null) {
        player.play(_tick, volume: 0);
        await Future<void>.delayed(Duration(milliseconds: wait));
      }
      (await record()).dispose();
    });
  }
}

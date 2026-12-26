import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const video = SoundDecision.hold(
    kinds: [SoundKind.videoSound],
    stance: SoundStance.take,
  );

  test('videos have the session in its mode for films', () {
    final setup = VideoSound.appleSetupOf(video)!;
    expect(setup.category, AppleSoundCategory.playback);
    expect(setup.mode, AppleSoundMode.moviePlayback);
  });

  test('anything beside them is set up as ever', () {
    for (final decision in const <SoundDecision>[
      SoundDecision.hold(
        kinds: [SoundKind.videoSound, SoundKind.voiceRecording],
        stance: SoundStance.take,
        input: SoundInput.system(),
      ),
      SoundDecision.rest(SoundResting.ambient),
      SoundDecision.rest(SoundResting.unchanged),
    ]) {
      expect(VideoSound.appleSetupOf(decision), AppleSoundSetup.of(decision));
    }
  });

  test('over the music of others on Android; it takes the sound on iOS', () {
    SoundStance stanceOn(SoundPlatform platform) => VideoSound.policyOf(
      platform,
    ).arbitration.stanceOf(SoundKind.videoSound, const SoundInputs());
    expect(stanceOn(SoundPlatform.android), SoundStance.mix);
    expect(stanceOn(SoundPlatform.ios), SoundStance.take);
  });

  for (final (platform, type) in [
    (TargetPlatform.iOS, isA<AppleSoundHands>()),
    (TargetPlatform.macOS, isA<AppleSoundHands>()),
  ]) {
    test('the hands on ${platform.name}', () async {
      debugDefaultTargetPlatformOverride = platform;
      final hands = VideoSound.hands();
      debugDefaultTargetPlatformOverride = null;
      expect(hands, type);
      await hands.dispose();
    });
  }
}

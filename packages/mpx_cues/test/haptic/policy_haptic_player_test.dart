import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_cues/mpx_cues.dart';
import 'package:mpx_cues/testing.dart';

void main() {
  late FakeSoundArbiter arbiter;
  late FakeHapticPlayer hand;

  setUp(() {
    arbiter = FakeSoundArbiter();
    hand = FakeHapticPlayer();
  });

  PolicyHapticPlayer playerOf(HapticPolicy policy) =>
      PolicyHapticPlayer(arbiter: arbiter, player: hand, policy: policy);

  group(
    'PolicyHapticPlayer',
    () => HapticPlayerContract.run(
      () => PolicyHapticPlayer(
        arbiter: FakeSoundArbiter(),
        player: FakeHapticPlayer(),
        policy: HapticPolicies.ios,
      ),
    ),
  );

  const isStill = {
    SoundPlatform.android: false,
    SoundPlatform.ios: true,
    SoundPlatform.desktop: false,
    SoundPlatform.web: false,
  };
  for (final MapEntry(key: platform, :value) in isStill.entries) {
    test('while the microphone records ${platform.name} is '
        '${value ? 'still' : 'not silenced'} (S-11, S-12)', () {
      final player = playerOf(HapticPolicies.of(platform));
      final recording = arbiter.file(
        const SoundClaim(SoundKind.voiceRecording),
      );
      player
        ..prepare(HapticKind.light)
        ..play(HapticKind.light);
      expect(hand.played, hasLength(value ? 0 : 1));
      expect(hand.prepared, hasLength(value ? 0 : 1));
      recording.dispose();
      player.play(HapticKind.error);
      expect(hand.played.last, HapticKind.error);
    });
  }

  const pattern = HapticPattern([
    HapticSegment.on(Duration(milliseconds: 100)),
  ], nearest: HapticKind.notification);

  for (final MapEntry(key: platform, :value) in isStill.entries) {
    test('while the microphone records a pattern on ${platform.name} is '
        '${value ? 'still' : 'not silenced'}, as a kind', () {
      final player = playerOf(HapticPolicies.of(platform));
      final recording = arbiter.file(
        const SoundClaim(SoundKind.voiceRecording),
      );
      player.playPattern(pattern);
      expect(hand.playedPatterns, hasLength(value ? 0 : 1));
      recording.dispose();
      player.playPattern(pattern);
      expect(hand.playedPatterns, hasLength(value ? 1 : 2));
    });
  }

  for (final support in HapticPatternSupport.values) {
    test('says ${support.name} of patterns where its player does', () {
      final player = PolicyHapticPlayer(
        arbiter: arbiter,
        player: FakeHapticPlayer(patternSupport: support),
        policy: HapticPolicies.ios,
      );
      expect(player.patternSupport, support);
    });
  }

  test('playback silences no haptic', () {
    arbiter.file(const SoundClaim(SoundKind.music));
    playerOf(HapticPolicies.ios).play(HapticKind.selection);
    expect(hand.played, [HapticKind.selection]);
  });

  test('a host takes the rule away', () {
    arbiter.file(const SoundClaim(SoundKind.voiceRecording));
    playerOf(const HapticPolicy()).play(HapticKind.light);
    expect(hand.played, [HapticKind.light]);
  });
}

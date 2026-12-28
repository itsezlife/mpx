import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

void main() {
  group('FakeSoundHands', () {
    SoundHandsContract.run(() {
      final hands = FakeSoundHands();
      return SoundHandsHarness(
        hands: hands,
        events: SoundSystemEvent.values.toSet(),
        begin: hands.begin,
        end: hands.end,
        refuseNext: () => hands.refusals = 1,
        output: () => SoundTestOutput(
          id: 1,
          isPaused: () => hands.pausedOutputs.contains(1),
        ),
      );
    });
  });

  group('FakeSoundArbiter', () {
    SoundArbiterContract.run(() {
      final arbiter = FakeSoundArbiter();
      return SoundArbiterHarness(
        arbiter: arbiter,
        refuseNext: () => arbiter.refuseNext = SoundRefusal.activationFailed,
      );
    });
  });

  group('PolicySoundArbiter', () {
    SoundArbiterContract.run(() {
      final hands = FakeSoundHands();
      final arbiter = PolicySoundArbiter(
        policy: const SoundPolicy(
          arbitration: SoundArbitrationPolicy(
            table: {
              SoundKind.music: {SoundKind.videoSound: SoundCell.pause()},
            },
          ),
        ),
        hands: hands,
      );
      return SoundArbiterHarness(
        arbiter: arbiter,
        refuseNext: () => hands.refusals = 1,
        dispose: arbiter.dispose,
      );
    });
  });
}

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

void main() {
  group('FakePlayerBackend', () {
    const broken = MediaKey.remote('broken');
    PlayerEngineHarness harness([
      PlayerEngineUse use = const PlayerEngineUse(),
    ]) {
      final backend = FakePlayerBackend(unplayable: {broken});
      return PlayerEngineHarness(
        backend: backend,
        playable: const MediaKey.remote('clip'),
        unplayable: broken,
        use: use,
        refusePlay: () => backend.refusesNextPlay = true,
        settle: () => Future<void>.delayed(Duration.zero),
      );
    }

    PlayerEngineContract.run(harness);

    group('for sound alone', () {
      PlayerEngineContract.core(() => harness(PlayerEngineUse.sound));
    });

    PlayerEngineContract.tap(() {
      final made = harness(PlayerEngineUse.sound);
      return PlayerEngineHarness(
        backend: made.backend,
        playable: made.playable,
        unplayable: made.unplayable,
        settle: made.settle,
        sounds: (engine) =>
            (engine as FakePlayerEngine).sound(Float32List(4096)),
      );
    });

    test('a volume over a time is one command', () {
      final engine = FakePlayerBackend().create(
        const MediaKey.remote('song'),
        use: PlayerEngineUse.sound,
      )..setVolume(0.05, over: const Duration(milliseconds: 500));

      expect(engine.state.value.volume, 0.05);
      expect(engine.volumeOver, const Duration(milliseconds: 500));
      engine
        ..setVolume(1)
        ..setOutput(const SoundOutput.device('usb'));
      expect(engine.volumeOver, Duration.zero);
      expect(engine.output, const SoundOutput.device('usb'));
    });
  });
}

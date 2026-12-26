import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_player/src/pcm/pcm_player.dart';
import 'package:mpx_player/src/pcm/pcm_sound_output.dart';

import '../native/simulated_host.dart';

void main() {
  test(
    'the platform knows a player by the functions that pause and release it, '
    'until before it is gone',
    skip: PcmPlayer.hasOutput ? null : 'no output of its own here',
    () async {
      final host = SimulatedHost();
      final player = PcmPlayer.pulled(PcmPlayer.drawn(Float32List(4800)));
      final output = await PcmSoundOutput.of(player, host: host);

      expect(host.soundOutputs, {
        output.id: (PcmPlayer.pauser, PcmPlayer.releaser, player.address),
      });

      await output.remove();
      await output.remove();
      expect(host.soundOutputs, isEmpty);
      expect(host.calls, ['removeSoundOutput ${output.id}']);
      await player.dispose();
    },
  );
}

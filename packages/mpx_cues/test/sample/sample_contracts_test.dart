import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_cues/mpx_cues.dart';
import 'package:mpx_cues/testing.dart';

const _asset = SampleSource.asset('tick.wav');
const _file = SampleSource.file('/tones/bell.wav');
const _broken = SampleSource.file('/tones/none.wav');

void main() {
  group('FakeSamplePlayer', () {
    SamplePlayerContract.run(() {
      final player = FakeSamplePlayer(broken: {_broken});
      return SamplePlayerHarness(
        player: player,
        asset: _asset,
        file: _file,
        broken: _broken,
        finish: () {
          for (final playback in player.sounding) {
            playback.finish();
          }
        },
      );
    });

    test('is silent when the test says so', () async {
      final player = FakeSamplePlayer()..isSilent = true;
      await player.load(_asset);
      expect(await player.play(_asset).ended, SampleEnd.silent);
      expect(player.plays, hasLength(1));
    });
  });

  for (final platform in SoundPlatform.values) {
    group('PolicySamplePlayer on ${platform.name}', () {
      SamplePlayerContract.run(() {
        final hands = FakeSampleHands(broken: {_broken});
        final player = PolicySamplePlayer(
          arbiter: FakeSoundArbiter(),
          hands: hands,
          policy: SamplePolicies.of(platform),
        );
        return SamplePlayerHarness(
          player: player,
          asset: _asset,
          file: _file,
          broken: _broken,
          finish: () {
            for (final voice in hands.sounding) {
              voice.finish();
            }
          },
          dispose: player.dispose,
        );
      });
    });
  }

  group('FakeSampleOutput', () {
    SampleOutputContract.run(() {
      final output = FakeSampleOutput(isBroken: (file) => file.isEmpty);
      return SampleOutputHarness(
        output: output,
        sound: Uint8List(1),
        broken: Uint8List(0),
        finish: () {
          for (final voice in output.sounding) {
            voice.finish();
          }
        },
      );
    });
  });

  group('FakeSampleHands', () {
    SampleHandsContract.run(() {
      final hands = FakeSampleHands(broken: {_broken});
      return SampleHandsHarness(
        hands: hands,
        asset: _asset,
        file: _file,
        broken: _broken,
        finish: () {
          for (final voice in hands.sounding) {
            voice.finish();
          }
        },
      );
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_cues/mpx_cues.dart';
import 'package:mpx_cues/testing.dart';

const _tick = SampleSource.asset('tick.wav');

/// How a sample is played, per platform (V-46, rows S-10): how many sound at
/// once, and what silences one nobody asked to hear. Android has one more than
/// the row says: a tone that still rings beside three ticks.
const _table =
    <SoundPlatform, ({int? voices, Set<RingerMode> silent, bool quiet})>{
      SoundPlatform.android: (
        voices: 4,
        silent: {RingerMode.vibrate, RingerMode.silent},
        quiet: true,
      ),
      SoundPlatform.ios: (voices: null, silent: {}, quiet: false),
      SoundPlatform.desktop: (voices: null, silent: {}, quiet: false),
      SoundPlatform.web: (voices: 1, silent: {}, quiet: false),
    };

/// What a tick does while something holds the sound (V-46, rows A-22, A-23
/// and A-24): whether it sounds, and the level of the holder under it.
const _holding = <SoundPlatform, Map<SoundKind, ({bool sounds, double level})>>{
  SoundPlatform.android: {
    SoundKind.music: (sounds: true, level: 1),
    SoundKind.voiceRecording: (sounds: false, level: 1),
  },
  SoundPlatform.ios: {
    SoundKind.music: (sounds: true, level: 1),
    SoundKind.voiceRecording: (sounds: true, level: 1),
  },
  SoundPlatform.desktop: {
    SoundKind.music: (sounds: true, level: .2),
    SoundKind.voiceRecording: (sounds: true, level: 1),
  },
  SoundPlatform.web: {
    SoundKind.music: (sounds: true, level: 1),
    SoundKind.voiceRecording: (sounds: true, level: 1),
  },
};

void main() {
  for (final MapEntry(key: platform, value: row) in _table.entries) {
    group(platform.name, () {
      late FakeSampleHands hands;
      late PolicySamplePlayer player;

      setUp(() async {
        hands = FakeSampleHands();
        player = PolicySamplePlayer(
          arbiter: FakeSoundArbiter(),
          hands: hands,
          policy: SamplePolicies.of(platform),
        );
        await player.load(_tick);
      });
      tearDown(() => player.dispose());

      test('V-46, S-10: voices at once', () {
        for (var i = 0; i < 8; i++) {
          player.play(_tick);
        }
        expect(hands.sounding, hasLength(row.voices ?? 8));
        // The newest are the ones that sound.
        expect(hands.sounding.last, hands.voices.last);
      });

      for (final ringer in RingerMode.values) {
        for (final isQuiet in [false, true]) {
          test('V-46: ringer ${ringer.name}, quiet mode $isQuiet', () {
            hands
              ..ringer = ringer
              ..isQuiet = isQuiet;
            final silent =
                row.silent.contains(ringer) || (row.quiet && isQuiet);
            player.play(_tick);
            expect(hands.voices, hasLength(silent ? 0 : 1));
            player.play(_tick, use: SampleUse.notification);
            expect(hands.voices, hasLength(silent ? 0 : 2));
            player.play(_tick, use: SampleUse.askedFor);
            expect(hands.voices, hasLength(silent ? 1 : 3));
          });
        }
      }

      for (final MapEntry(key: kind, value: cell)
          in _holding[platform]!.entries) {
        test('V-46, A-22 to A-24: over ${kind.name}', () async {
          final arbiter = PolicySoundArbiter(
            policy: SoundPolicies.of(platform),
            hands: FakeSoundHands(),
          );
          addTearDown(arbiter.dispose);
          final player = PolicySamplePlayer(
            arbiter: arbiter,
            hands: hands,
            policy: SamplePolicies.of(platform),
          );
          await player.load(_tick);
          final holder = arbiter.file(SoundClaim(kind));
          await pumpEventQueue();
          expect(holder.verdict, const SoundVerdict.goOn());

          final playback = player.play(_tick);
          expect(hands.voices, hasLength(cell.sounds ? 1 : 0));
          expect(arbiter.holders, [holder.claim]);
          expect(_levelOf(holder.verdict), cell.level);

          if (cell.sounds) hands.voices.single.finish();
          await playback.ended;
          expect(_levelOf(holder.verdict), 1);
          expect(holder.isOver, isFalse);
          holder.dispose();
        });
      }
    });
  }
}

double _levelOf(SoundVerdict verdict) => switch (verdict) {
  SoundVerdict$GoOn(playing: true) => 1,
  SoundVerdict$GoOnAtLevel(:final level) => level,
  _ => 0,
};

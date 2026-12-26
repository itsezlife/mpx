import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/mpx_player.dart';

import 'shared_player_bench.dart';

/// What the slots do to each other under the arbiter's own presets: one case
/// per cell of the second table.
void main() {
  final voice = SharedPlayerBench.voiceItem('voice');
  final after = SharedPlayerBench.voiceItem('after');
  final song = SharedPlayerBench.musicItem('song');

  const empty = 'empty';
  const paused = 'paused';
  const playing = 'playing';

  String shown(PlaybackSlotState state) => switch (state) {
    PlaybackSlotState$Empty() => empty,
    PlaybackSlotState$Loading() => 'loading',
    PlaybackSlotState$Playing() => playing,
    PlaybackSlotState$Paused() => paused,
    PlaybackSlotState$Failed() => 'failed',
  };

  void moment(
    String name,
    // Android, iOS, desktop, web.
    List<String> wanted,
    String Function(SharedPlayerBench bench, FakeSoundHands hands) body,
  ) {
    for (final platform in SoundPlatform.values) {
      test('$name, ${platform.name}: ${wanted[platform.index]}', () {
        final hands = FakeSoundHands();
        final sounds = SoundPolicies.of(platform);
        SharedPlayerBench.run(
          (bench) {
            for (final item in [voice, after]) {
              bench.transfers.setFile(item.media, '/${item.key.id}');
            }
            expect(body(bench, hands), wanted[platform.index]);
          },
          policy: SharedPlayerPolicy.of(platform),
          routes: sounds.routes,
          arbiter: () => PolicySoundArbiter(policy: sounds, hands: hands),
        );
      });
    }
  }

  // How loud the music is, beside the volume of its user.
  String heard(SharedPlayerBench bench) {
    final music = shown(bench.music);
    if (music != playing) return music;
    final engine = bench.engineOf(song);
    expect(engine.state.value.playing, isTrue);
    final policy = bench.policy.volume;
    final level = engine.state.value.volume / policy.gainOf(policy.initial);
    return '$music at ${(level * 100).round()} %, '
        '${engine.volumeOver.inMilliseconds} ms';
  }

  moment(
    'T-01 a voice starts over playing music: the music',
    [paused, paused, 'playing at 5 %, 500 ms', empty],
    (bench, hands) {
      bench.start(song);
      bench.start(voice);
      expect(shown(bench.voice), playing);
      return heard(bench);
    },
  );

  moment(
    'T-02 the voice is over: the music',
    [paused, paused, 'playing at 100 %, 500 ms', empty],
    (bench, hands) {
      bench.start(song);
      bench.start(voice).advance(SharedPlayerBench.length);
      bench.settle();
      expect(shown(bench.voice), empty);
      return heard(bench);
    },
  );

  moment(
    'T-02 the voice is closed: the music',
    [paused, paused, 'playing at 100 %, 500 ms', empty],
    (bench, hands) {
      bench.start(song);
      bench.start(voice);
      bench.player.voice.close();
      bench.settle();
      return heard(bench);
    },
  );

  moment(
    'T-02 and its user plays it on: the music',
    [playing, playing, playing, empty],
    (bench, hands) {
      bench.start(song);
      bench.start(voice);
      bench.player.voice.close();
      bench.settle();
      bench.player.music.play();
      bench.settle();
      return shown(bench.music);
    },
  );

  moment(
    'T-03 music starts over a playing voice: the voice',
    [empty, empty, playing, empty],
    (bench, hands) {
      bench.start(voice);
      bench.start(song);
      expect(shown(bench.music), playing);
      return shown(bench.voice);
    },
  );

  moment(
    'T-04 another voice of the queue follows: the music',
    [paused, paused, 'playing at 5 %, 500 ms', empty],
    (bench, hands) {
      bench.start(song);
      final states = valuesOf(bench.player.music.state);
      bench
          .start(voice, queue: PlaybackList([voice, after]))
          .advance(SharedPlayerBench.length);
      bench.settle();
      expect(bench.voice.item, after);
      expect(shown(bench.voice), playing);
      expect(
        states.whereType<PlaybackSlotState$Playing>().length,
        lessThanOrEqualTo(1),
        reason: 'the music does not come up between two voices',
      );
      return heard(bench);
    },
  );

  moment(
    'T-05 a brief loss ends: the music',
    [playing, paused, playing, paused],
    (bench, hands) {
      bench.start(song);
      hands.begin(SoundSystemEvent.lostBriefly);
      bench.settle();
      hands.end(SoundSystemEvent.lostBriefly);
      bench.settle();
      return shown(bench.music);
    },
  );

  moment(
    'T-06 the output goes away: the voice',
    [paused, paused, playing, playing],
    (bench, hands) {
      bench.start(voice);
      hands.begin(SoundSystemEvent.outputGone);
      bench.settle();
      return shown(bench.voice);
    },
  );

  moment(
    'T-07 paused music, then a voice and its end: the music',
    [paused, paused, paused, empty],
    (bench, hands) {
      bench.start(song);
      bench.player.music.pause();
      bench.start(voice).advance(SharedPlayerBench.length);
      bench.settle();
      return shown(bench.music);
    },
  );

  // What a press starts, of a round and a video that are both shown whole.
  String? pressed(SharedPlayerBench bench) => bench.player.volumeKeyPressed([
    const PlaybackSighting('round', share: 1, isListened: true),
    const PlaybackSighting('video', share: 1, isListened: false),
  ]);

  void key(
    String name,
    // Android, iOS, desktop, web.
    List<String?> wanted,
    void Function(SharedPlayerBench bench, FakeSoundHands hands, SoundArbiter)
    body,
  ) {
    for (final platform in SoundPlatform.values) {
      test('P-45 a volume key $name, ${platform.name}: '
          '${wanted[platform.index]}', () {
        final hands = FakeSoundHands();
        final sounds = SoundPolicies.of(platform);
        final arbiter = PolicySoundArbiter(policy: sounds, hands: hands);
        SharedPlayerBench.run(
          (bench) {
            body(bench, hands, arbiter);
            bench.settle();
            expect(pressed(bench), wanted[platform.index]);
          },
          policy: SharedPlayerPolicy.of(platform),
          routes: sounds.routes,
          arbiter: () => arbiter,
        );
      });
    }
  }

  key('at rest', ['round', 'video', null, null], (_, _, _) {});
  key('while music plays', [null, null, null, null], (bench, _, _) {
    bench.start(song);
  });
  key('while a voice is paused', [null, null, null, null], (bench, _, _) {
    bench.transfers.setFile(voice.media, '/voice');
    bench.start(voice);
    bench.player.voice.pause();
  });
  key('while another video sounds', ['round', null, null, null], (
    _,
    _,
    arbiter,
  ) {
    arbiter.file(const SoundClaim(SoundKind.videoSound));
  });
  key('while another app plays', ['round', null, null, null], (_, hands, _) {
    hands.begin(SoundSystemEvent.anotherApp);
  });
  key('during a call', [null, null, null, null], (_, _, arbiter) {
    arbiter.file(const SoundClaim(SoundKind.call));
  });
  test('T-05 paused by its user meanwhile: it does not come back', () {
    final hands = FakeSoundHands();
    SharedPlayerBench.run(
      (bench) {
        bench.start(song);
        hands.begin(SoundSystemEvent.lostBriefly);
        bench.settle();
        bench.player.music.pause();
        hands.end(SoundSystemEvent.lostBriefly);
        bench.settle();
        expect(shown(bench.music), paused);
      },
      policy: SharedPlayerPolicy.$Android,
      arbiter: () =>
          PolicySoundArbiter(policy: SoundPolicies.android, hands: hands),
    );
  });

  test('away from the ear: paused, and played on from there', () {
    final hands = FakeSoundHands();
    SharedPlayerBench.run(
      (bench) {
        bench.start(voice).advance(const Duration(seconds: 5));
        bench.transfers.setFile(voice.media, '/voice');
        hands.setNear(near: true);
        bench.settle();
        expect(bench.engineOf(voice).output, const SoundOutput.earpiece());
        hands.setNear(near: false);
        bench.settle();
        expect(shown(bench.voice), paused);
        bench.player.voice.play();
        bench.settle();
        expect(shown(bench.voice), playing);
        expect(bench.player.voice.position, const Duration(seconds: 5));
        // The sensor is still listened to while it is paused.
        hands.setNear(near: true);
        bench.settle();
        hands.setNear(near: false);
        bench.settle();
        expect(shown(bench.voice), paused);
        expect((hands.applied.last as SoundDecision$Hold).watchesNear, isTrue);
      },
      routes: SoundPolicies.ios.routes,
      arbiter: () =>
          PolicySoundArbiter(policy: SoundPolicies.ios, hands: hands),
    );
  });

  for (final (name, preset, comesBack) in [
    ('ios', SoundPolicies.ios, playing),
    ('android', SoundPolicies.android, paused),
  ]) {
    test('P-37 at the ear again: $comesBack, $name', () {
      final hands = FakeSoundHands();
      SharedPlayerBench.run(
        (bench) {
          bench.start(voice).advance(const Duration(seconds: 5));
          for (var i = 0; i < 2; i++) {
            hands.setNear(near: true);
            bench.settle();
            hands.setNear(near: false);
            bench.settle();
            expect(shown(bench.voice), paused);
          }
          hands.setNear(near: true);
          bench.settle();
          expect(shown(bench.voice), comesBack);
          expect(bench.engineOf(voice).output, const SoundOutput.earpiece());
          expect(bench.player.voice.position, const Duration(seconds: 5));
        },
        routes: preset.routes,
        arbiter: () => PolicySoundArbiter(policy: preset, hands: hands),
      );
    });
  }

  test('P-37 what a recording or a phone call paused does not play for the '
      'ear', () {
    final hands = FakeSoundHands();
    late PolicySoundArbiter arbiter;
    SharedPlayerBench.run(
      (bench) {
        bench.start(voice).advance(const Duration(seconds: 5));
        final recording = arbiter.file(
          const SoundClaim(
            SoundKind.voiceRecording,
            output: SoundOutput.earpiece(),
          ),
        );
        bench.settle();
        hands.setNear(near: true);
        bench.settle();
        expect(shown(bench.voice), paused);
        expect(recording.verdict, const SoundVerdict.goOn());
        recording.dispose();
        bench.settle();

        bench.player.voice.play();
        bench.settle();
        expect(shown(bench.voice), playing);
        hands
          ..begin(SoundSystemEvent.interruption)
          ..setNear(near: false)
          ..setNear(near: true);
        bench.settle();
        expect(shown(bench.voice), paused);
        hands.end(SoundSystemEvent.interruption);
        bench.settle();
        expect(shown(bench.voice), paused);
      },
      routes: SoundPolicies.ios.routes,
      arbiter: () =>
          arbiter = PolicySoundArbiter(policy: SoundPolicies.ios, hands: hands),
    );
  });

  test('the platform pauses what is armed; the slot is paused after it', () {
    final hands = FakeSoundHands();
    SharedPlayerBench.run(
      (bench) {
        final engine = bench.start(song);
        expect(hands.armed[SoundSystemEvent.outputGone], {engine.soundOutput});
        hands.begin(SoundSystemEvent.outputGone);
        bench.settle();
        expect(shown(bench.music), paused);
      },
      arbiter: () =>
          PolicySoundArbiter(policy: SoundPolicies.android, hands: hands),
    );
  });

  test('the platform does not give the sound: refused, the slot empty', () {
    final hands = FakeSoundHands(result: SoundApplied.failed);
    SharedPlayerBench.run(
      (bench) {
        final refusals = bench.refusals;
        bench.start(song);
        expect(shown(bench.music), empty);
        expect(refusals, [('song', PlaybackProblem.activationFailed)]);
      },
      arbiter: () =>
          PolicySoundArbiter(policy: SoundPolicies.android, hands: hands),
    );
  });
}

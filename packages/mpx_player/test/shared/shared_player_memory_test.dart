import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

import 'shared_player_bench.dart';

/// What a player remembers: one case per row of the memory table.
void main() {
  const voice = PlaybackSlotKind.voice;
  const music = PlaybackSlotKind.music;
  const minute = Duration(minutes: 1);
  final a = SharedPlayerBench.voiceItem('a');
  final song = SharedPlayerBench.musicItem('song');
  late FakePlaybackStore store;
  setUp(() => store = FakePlaybackStore());

  void row(
    String name,
    void Function(SharedPlayerBench bench) body, {
    SharedPlayerPolicy policy = const SharedPlayerPolicy(),
    Duration duration = SharedPlayerBench.length,
  }) => test(
    name,
    () => SharedPlayerBench.run(
      body,
      policy: policy.copyWith(needsWhole: {}),
      duration: duration,
      store: store,
    ),
  );

  group('speed', () {
    row('R-01 is rounded, held in the range, applied and kept', (bench) {
      final engine = bench.start(a);
      bench.player.voice.setSpeed(1.6789);
      expect(bench.voice.speed, 1.7);
      expect(engine.state.value.speed, 1.7);
      expect(store.speedOf(voice)?.speed, 1.7);
      bench.player.voice.setSpeed(100);
      expect(bench.voice.speed, 2.5);
      bench.player.voice.setSpeed(0);
      expect(bench.voice.speed, 0.5);
    });

    row('R-02 of one slot leaves the other\'s', (bench) {
      bench
        ..start(a)
        ..start(song);
      bench.player.voice.setSpeed(2);
      expect(bench.music.speed, 1);
      expect(bench.engineOf(song).state.value.speed, 1);
      expect(store.speedOf(music), isNull);
      bench.player.music.setSpeed(1.2);
      expect(bench.voice.speed, 2);
      expect(store.speedOf(voice)?.speed, 2);
      expect(store.speedOf(music)?.speed, 1.2);
    });

    for (final (name, policy, gate) in [
      ('android', SharedPlayerPolicy.$Android, minute * 10),
      ('ios', SharedPlayerPolicy.$IOS, minute * 10),
      ('desktop', SharedPlayerPolicy.$Desktop, minute * 20),
    ]) {
      row(
        'R-03 a song under the gate plays at 1, $name',
        (bench) {
          bench.player.music.setSpeed(1.5);
          final engine = bench.start(song);
          expect(bench.music.speed, 1);
          expect(engine.state.value.speed, 1);
          expect(store.speedOf(music)?.speed, 1.5);
          bench.player.music.close();
          expect(bench.music.speed, 1.5);
        },
        policy: policy,
        duration: gate - const Duration(seconds: 1),
      );

      row(
        'R-04 a song at the gate takes it, once its length is known, $name',
        (bench) {
          bench.player.music.setSpeed(1.5);
          bench.player.play(song);
          expect(bench.music.speed, 1);
          bench.settle();
          expect(bench.music.speed, 1.5);
          expect(bench.engineOf(song).state.value.speed, 1.5);
        },
        policy: policy,
        duration: gate,
      );
    }

    row('R-04 a song of any length in a browser', (bench) {
      bench.player.music.setSpeed(1.5);
      bench.start(song);
      expect(bench.music.speed, 1.5);
    }, policy: SharedPlayerPolicy.$Web);

    test('R-05 each slot starts with the speed kept', () {
      store
        ..keepSpeed(voice, const PlaybackKeptSpeed(1.7, other: 1.7))
        ..keepSpeed(music, const PlaybackKeptSpeed(1, other: 0.5));
      SharedPlayerBench.run((bench) {
        expect(bench.voice.speed, 1.7);
        expect(bench.start(a).state.value.speed, 1.7);
        expect(bench.music.speed, 1);
        expect(bench.player.voice.otherSpeed, 1.7);
        expect(bench.player.music.otherSpeed, 0.5);
      }, store: store);
    });

    row(
      'R-06 the other speed: the policy\'s, then the last that is not 1',
      (bench) {
        final slot = bench.player.voice;
        expect(slot.otherSpeed, 1.8);
        slot
          ..setSpeed(1.2)
          ..setSpeed(1);
        expect(slot.otherSpeed, 1.2);
        expect(store.speedOf(voice), const PlaybackKeptSpeed(1, other: 1.2));
        expect(bench.player.music.otherSpeed, 1.8);
      },
      policy: SharedPlayerPolicy.$Android,
    );

    row('R-07 a scan is not kept', (bench) {
      bench.start(song);
      bench.player.music
        ..scan(4)
        ..scan(null);
      expect(store.speeds, isEmpty);
    });
  });
}

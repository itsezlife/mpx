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

  group('position', () {
    const second = Duration(seconds: 1);
    const long = Duration(minutes: 30);
    final b = SharedPlayerBench.voiceItem('b');

    row(
      'R-10 a long item: every so often, as it pauses, as it leaves',
      (bench) {
        final engine = bench.start(a)..advance(minute);
        expect(store.positions, isEmpty);
        bench.elapse(1000);
        expect(store.positionOf(a.key), minute);
        engine.advance(second);
        bench.player.voice.pause();
        expect(store.positionOf(a.key), minute + second);
        bench.player.voice.seekTo(minute * 2);
        bench.elapse(5000);
        bench.player.voice.close();
        expect(store.positionOf(a.key), minute * 2);
      },
      policy: SharedPlayerPolicy.$Android,
      duration: long,
    );

    row(
      'R-10 by the time of the rule',
      (bench) {
        bench.start(a).advance(minute);
        bench.elapse(1999);
        expect(store.positions, isEmpty);
        bench.elapse(1);
        expect(store.positionOf(a.key), minute);
      },
      policy: SharedPlayerPolicy.$IOS,
      duration: long,
    );

    row(
      'R-11 on the desktop only as another takes its place, not on a close',
      (bench) {
        bench.start(a).advance(minute);
        bench
          ..elapse(5000)
          ..player.voice.pause();
        expect(store.positions, isEmpty);
        bench.start(b).advance(minute * 2);
        expect(store.positions, {a.key: minute});
        bench.player.voice.close();
        expect(store.positions, {a.key: minute});
      },
      policy: SharedPlayerPolicy.$Desktop,
      duration: long,
    );

    row(
      'R-12 outside the band it is forgotten',
      (bench) {
        store.keepPosition(a.key, minute);
        bench.start(a);
        bench.player.voice.seekTo(second * 2);
        bench.elapse(2000);
        expect(store.positions, isEmpty);
      },
      policy: SharedPlayerPolicy.$IOS,
      duration: long,
    );

    for (final platform in ['android', 'ios', 'desktop']) {
      row(
        'R-13 the end forgets it, $platform',
        (bench) {
          bench.start(a, queue: PlaybackList([a, b])).advance(minute);
          bench.elapse(2000);
          bench.engineOf(a).advance(long);
          bench.settle();
          expect(bench.voice.item, b);
          expect(store.positionOf(a.key), isNull);
        },
        policy: switch (platform) {
          'android' => SharedPlayerPolicy.$Android,
          'ios' => SharedPlayerPolicy.$IOS,
          _ => SharedPlayerPolicy.$Desktop,
        },
        duration: long,
      );
    }

    row(
      'R-13 also when it stays, or repeats',
      (bench) {
        bench.start(song).advance(minute);
        bench.elapse(1000);
        bench.engineOf(song).advance(long);
        bench.settle();
        expect(bench.music, holds<PlaybackSlotState$Paused>(song));
        expect(store.positions, isEmpty);
        bench.player.music
          ..setRepeat(PlaybackRepeat.one)
          ..play();
        bench.settle();
        bench.engineOf(song).advance(minute);
        bench.elapse(1000);
        bench.engineOf(song).advance(long);
        bench.settle();
        expect(store.positions, isEmpty);
      },
      policy: SharedPlayerPolicy.$Android,
      duration: long,
    );

    row(
      'R-14 it goes on from there, from a press and from a queue',
      (bench) {
        store
          ..keepPosition(a.key, minute * 3)
          ..keepPosition(b.key, minute * 4);
        bench.start(a, queue: PlaybackList([a, b]));
        expect(bench.player.voice.position, minute * 3);
        bench.player.voice.next();
        bench.settle();
        expect(bench.player.voice.position, minute * 4);
      },
      policy: SharedPlayerPolicy.$Android,
      duration: long,
    );

    row(
      'R-14 not from outside the band',
      (bench) {
        final known = PlaybackItem(
          key: a.key,
          kind: a.kind,
          media: a.media,
          mimeType: a.mimeType,
          duration: long,
        );
        store.keepPosition(a.key, long - second);
        bench.start(known);
        expect(bench.player.voice.position, Duration.zero);
      },
      policy: SharedPlayerPolicy.$Android,
      duration: long,
    );

    row(
      'R-15 a place asked for goes before',
      (bench) {
        store.keepPosition(a.key, minute * 3);
        bench.player.play(a, startAt: Duration.zero);
        bench.settle();
        expect(bench.player.voice.position, Duration.zero);
      },
      policy: SharedPlayerPolicy.$Android,
      duration: long,
    );

    row('R-16 a short item keeps nothing', (bench) {
      bench.start(a).advance(second * 30);
      bench.elapse(3000);
      bench.player.voice.pause();
      expect(store.positions, isEmpty);
    }, policy: SharedPlayerPolicy.$Android);

    row(
      'R-16 and what is there for one is not used',
      (bench) {
        store.keepPosition(a.key, second * 30);
        bench.start(
          PlaybackItem(
            key: a.key,
            kind: a.kind,
            media: a.media,
            mimeType: a.mimeType,
            duration: minute,
          ),
        );
        expect(bench.player.voice.position, Duration.zero);
      },
      policy: SharedPlayerPolicy.$Android,
    );

    row(
      'R-16 a kind with no rule',
      (bench) {
        final round = SharedPlayerBench.roundItem('round');
        store.keepPosition(round.key, minute);
        bench.start(round);
        expect(bench.player.voice.position, Duration.zero);
        bench.start(a).advance(minute);
        bench.elapse(5000);
        expect(store.positions.keys, [round.key]);
      },
      policy: SharedPlayerPolicy.$Web,
      duration: long,
    );

    row(
      'R-17 a deleted one is forgotten',
      (bench) {
        final queue = PlaybackList([a, b]);
        bench.start(a, queue: queue).advance(minute);
        bench.elapse(1000);
        queue.items = [b];
        expect(store.positions, isEmpty);
      },
      policy: SharedPlayerPolicy.$Android,
      duration: long,
    );

    row(
      'R-18 one kept on a switch is used once',
      (bench) {
        store.keepPosition(a.key, minute * 3);
        bench.start(a);
        expect(bench.player.voice.position, minute * 3);
        expect(store.positions, isEmpty);
      },
      policy: SharedPlayerPolicy.$Desktop,
      duration: long,
    );
  });
}

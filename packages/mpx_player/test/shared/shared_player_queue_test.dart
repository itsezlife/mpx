import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

import 'shared_player_bench.dart';

/// The player over a queue from a source, under each platform's presets.
void main() {
  void row(
    String name,
    void Function(SharedPlayerBench bench, PlaybackQueuePolicy rules) body, {
    Set<SoundPlatform>? on,
    bool hasPictures = true,
  }) {
    for (final platform in on ?? SoundPlatform.values.toSet()) {
      test('$name, ${platform.name}', () {
        SharedPlayerBench.run(
          (bench) => body(bench, PlaybackQueuePolicy.of(platform)),
          // What must be whole is not what these are about.
          policy: SharedPlayerPolicy.of(platform).copyWith(needsWhole: {}),
          hasPictures: hasPictures,
        );
      });
    }
  }

  List<PlaybackItem> voices(int count) => [
    for (var i = 0; i < count; i++) SharedPlayerBench.voiceItem('$i'),
  ];

  void finish(SharedPlayerBench bench, PlaybackSlot slot) {
    bench.engineOf(slot.state.value.item!).advance(SharedPlayerBench.length);
    bench.settle();
  }

  row('P-11, P-12 voices to the newest, then the slot is empty', (
    bench,
    rules,
  ) {
    final source = FakePlaybackQueueSource(voices(4));
    bench.start(
      source.items[1],
      queue: PlaybackSourceQueue(source, policy: rules),
    );
    finish(bench, bench.player.voice);
    expect(bench.voice.item, source.items[2]);
    finish(bench, bench.player.voice);
    expect(bench.voice.item, source.items[3]);
    finish(bench, bench.player.voice);
    expect(bench.voice, isA<PlaybackSlotState$Empty>());
    expect(source.isHeard, isFalse);
  });

  row('P-10 the item goes while it plays: the slot is empty', (bench, rules) {
    final source = FakePlaybackQueueSource(voices(4));
    bench.start(
      source.items[1],
      queue: PlaybackSourceQueue(source, policy: rules),
    );
    source.remove(source.items[2].key);
    expect(bench.voice.item, source.items[1]);
    source.remove(source.items[1].key);
    bench.elapse(1000);
    expect(bench.voice, isA<PlaybackSlotState$Empty>());
    expect(bench.sound.holding, isEmpty);
  });

  row('P-15 the queue outlives the screen it was started from', (bench, rules) {
    final source = FakePlaybackQueueSource(voices(4));
    bench.start(
      source.items[1],
      queue: PlaybackSourceQueue(source, policy: rules),
    );
    bench.player.leaveOwner('chat');
    finish(bench, bench.player.voice);
    expect(bench.voice.item, source.items[2]);
  });

  row('M-17 the end of the music', (bench, rules) {
    final source = FakePlaybackQueueSource([
      SharedPlayerBench.musicItem('a'),
      SharedPlayerBench.musicItem('b'),
    ]);
    final last = rules.music.next == PlaybackEnd.newest
        ? source.items.last
        : source.items.first;
    bench.start(last, queue: PlaybackSourceQueue(source, policy: rules));
    finish(bench, bench.player.music);
    final stays =
        bench.policy.atQueueEndOf(PlaybackSlotKind.music) ==
        PlaybackQueueEnd.staysAtStart;
    expect(bench.music.item, stays ? last : isNull);
  });

  row('B-30 next after the end goes round', (bench, rules) {
    final source = FakePlaybackQueueSource([
      SharedPlayerBench.musicItem('a'),
      SharedPlayerBench.musicItem('b'),
    ]);
    bench.start(
      source.items.first,
      queue: PlaybackSourceQueue(source, policy: rules),
    );
    finish(bench, bench.player.music);
    expect(bench.music, holds<PlaybackSlotState$Paused>(source.items.first));
    bench.player.music.next();
    bench.settle();
    expect(bench.music, holds<PlaybackSlotState$Playing>(source.items.last));
  }, on: {SoundPlatform.android});

  row(
    'rounds nothing here plays are passed over, pages of them too',
    (bench, rules) {
      final first = SharedPlayerBench.voiceItem('first');
      final last = SharedPlayerBench.voiceItem('last');
      final source = FakePlaybackQueueSource([
        first,
        for (var i = 0; i < 80; i++) SharedPlayerBench.roundItem('$i'),
        last,
      ]);
      bench.start(first, queue: PlaybackSourceQueue(source, policy: rules));
      finish(bench, bench.player.voice);
      expect(bench.voice, holds<PlaybackSlotState$Playing>(last));
    },
    hasPictures: false,
  );

  row('B-28 a long queue pages while it plays, with no view', (bench, rules) {
    final source = FakePlaybackQueueSource(voices(100));
    bench.start(
      source.items.first,
      queue: PlaybackSourceQueue(source, policy: rules),
    );
    for (var i = 1; i < 100; i++) {
      finish(bench, bench.player.voice);
      expect(bench.voice.item, source.items[i]);
    }
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

import 'shared_player_bench.dart';

void main() {
  final items = [
    for (final id in 'abcd'.split('')) SharedPlayerBench.voiceItem(id),
  ];

  group('PlaybackList', () {
    PlaybackQueueContract.run(() {
      final queue = PlaybackList(items);
      addTearDown(queue.dispose);
      return PlaybackQueueSubject(
        queue: queue,
        items: items,
        remove: (key) =>
            queue.items = [...queue.items.where((item) => item.key != key)],
      );
    });
  });

  group('FakePlaybackQueue', () {
    PlaybackQueueContract.run(() {
      final queue = FakePlaybackQueue(items);
      addTearDown(queue.dispose);
      return PlaybackQueueSubject(
        queue: queue,
        items: items,
        remove: (key) =>
            queue.items = [...queue.items.where((item) => item.key != key)],
      );
    });
  });

  for (final (name, reach) in [
    ('PlaybackSourceQueue', const PlaybackReach(page: 10, margin: 2)),
    (
      'PlaybackSourceQueue, an item at a time',
      const PlaybackReach(page: 1, margin: 1),
    ),
  ]) {
    group(name, () {
      PlaybackQueueContract.run(() {
        final source = FakePlaybackQueueSource(items);
        final queue = PlaybackSourceQueue(
          source,
          policy: PlaybackQueuePolicy(voice: PlaybackQueueRules(reach: reach)),
        );
        addTearDown(queue.dispose);
        return PlaybackQueueSubject(
          queue: queue,
          items: items,
          remove: source.remove,
        );
      });
    });
  }
}

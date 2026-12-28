import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_player/testing.dart';

import 'shared_player_bench.dart';

void main() {
  group('FakePlaybackQueueSource', () {
    PlaybackQueueSourceContract.run(() {
      final items = [
        for (final id in ['a', 'b', 'c', 'd', 'e', 'f'])
          SharedPlayerBench.voiceItem(id),
      ];
      final source = FakePlaybackQueueSource(items);
      return PlaybackQueueSourceSubject(
        source: source,
        items: items,
        add: () {
          final added = SharedPlayerBench.voiceItem('new');
          source.put(added);
          return added;
        },
        remove: source.remove,
      );
    });
  });
}

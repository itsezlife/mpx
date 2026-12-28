import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

import 'shared_player_bench.dart';

void main() {
  for (final moment in PlaybackMoment.values) {
    group('FakePlaybackListenedSink that counts ${moment.name}', () {
      PlaybackListenedSinkContract.run(() {
        final sink = FakePlaybackListenedSink(counts: moment);
        return PlaybackListenedSinkSubject(
          sink: sink,
          items: [
            SharedPlayerBench.voiceItem('a'),
            SharedPlayerBench.voiceItem('b'),
          ],
          listened: () => [for (final item in sink.listened) item.key],
        );
      });
    });
  }
}

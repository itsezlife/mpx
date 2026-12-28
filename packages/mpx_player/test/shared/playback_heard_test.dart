import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

import 'shared_player_bench.dart';

void main() {
  final a = SharedPlayerBench.musicItem('a');
  final b = SharedPlayerBench.musicItem('b');

  PlayerTimeRange range(int from, int to) =>
      PlayerTimeRange(Duration(seconds: from), Duration(seconds: to));

  group('PlaybackHeard', () {
    test('in order as heard; merged from the beginning, none twice', () {
      final heard = PlaybackHeard(a, [
        range(20, 30),
        range(0, 5),
        range(25, 40),
        range(5, 6),
        range(26, 27),
      ]);
      expect(heard.ranges.first, range(20, 30));
      expect(heard.merged, [range(0, 6), range(20, 40)]);
      expect(heard.total, const Duration(seconds: 26));
    });

    test('of nothing is nothing', () {
      expect(PlaybackHeard(a, const []).merged, isEmpty);
      expect(PlaybackHeard(a, const []).total, Duration.zero);
    });
  });

  group('FakePlaybackHeardSink', () {
    PlaybackHeardSinkContract.run(() {
      final sink = FakePlaybackHeardSink();
      return PlaybackHeardSinkSubject(
        sink: sink,
        items: [a, b],
        passedOn: () => [
          for (final heard in sink.reports) (heard.item.key, heard.total),
        ],
      );
    });
  });

  group('FakePlaybackCoverResolver', () {
    const cover = MediaKey.remote('cover');
    PlaybackCoverResolverContract.run(
      () => PlaybackCoverResolverSubject(
        resolver: FakePlaybackCoverResolver({a.key: cover}),
        covered: a,
        cover: cover,
        bare: b,
      ),
    );
  });
}

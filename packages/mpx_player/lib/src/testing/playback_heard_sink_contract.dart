import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_player/src/player/player_state.dart';
import 'package:mpx_player/src/shared/playback_heard.dart';
import 'package:mpx_player/src/shared/playback_item.dart';

/// What [PlaybackHeardSinkContract] tests: a sink, two items it counts, and
/// what it made of them.
final class PlaybackHeardSinkSubject {
  /// Creates a subject.
  const PlaybackHeardSinkSubject({
    required this.sink,
    required this.items,
    required this.passedOn,
  });

  /// The sink.
  final PlaybackHeardSink sink;

  /// Two items of a kind the sink counts.
  final List<PlaybackItem> items;

  /// How much was heard in each play the sink passed on, oldest first.
  final FutureOr<List<(PlaybackItemKey, Duration)>> Function() passedOn;
}

/// What every [PlaybackHeardSink] does.
abstract final class PlaybackHeardSinkContract {
  /// Declares the tests over the sinks [create] makes.
  static void run(FutureOr<PlaybackHeardSinkSubject> Function() create) {
    late PlaybackHeardSinkSubject subject;
    late PlaybackItem a;
    late PlaybackItem b;

    setUp(() async {
      subject = await create();
      [a, b] = subject.items;
    });

    PlaybackHeard play(PlaybackItem item, int from, int to) => PlaybackHeard(
      item,
      [PlayerTimeRange(Duration(seconds: from), Duration(seconds: to))],
    );

    test('passes on each play, in order', () async {
      subject.sink
        ..heard(play(a, 0, 10))
        ..heard(play(b, 5, 25));
      await pumpEventQueue();
      expect(await subject.passedOn(), [
        (a.key, const Duration(seconds: 10)),
        (b.key, const Duration(seconds: 20)),
      ]);
    });

    test('the same item again is another play', () async {
      subject.sink
        ..heard(play(a, 0, 10))
        ..heard(play(a, 0, 10));
      await pumpEventQueue();
      expect(await subject.passedOn(), [
        (a.key, const Duration(seconds: 10)),
        (a.key, const Duration(seconds: 10)),
      ]);
    });
  }
}

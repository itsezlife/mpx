import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/playback_listened_sink.dart';

/// What [PlaybackListenedSinkContract] tests: a sink, two items it was told
/// nothing of, and what it made of them.
final class PlaybackListenedSinkSubject {
  /// Creates a subject.
  const PlaybackListenedSinkSubject({
    required this.sink,
    required this.items,
    required this.listened,
  });

  /// The sink.
  final PlaybackListenedSink sink;

  /// Two items nobody listened to.
  final List<PlaybackItem> items;

  /// The items the sink passed on as listened to, as often as it did.
  final FutureOr<List<PlaybackItemKey>> Function() listened;
}

/// What every [PlaybackListenedSink] does, whatever moment counts for it.
abstract final class PlaybackListenedSinkContract {
  /// Declares the tests over the sinks [create] makes.
  static void run(FutureOr<PlaybackListenedSinkSubject> Function() create) {
    late PlaybackListenedSinkSubject subject;
    late PlaybackListenedSink sink;
    late PlaybackItem a;
    late PlaybackItem b;

    setUp(() async {
      subject = await create();
      sink = subject.sink;
      [a, b] = subject.items;
    });

    Future<List<PlaybackItemKey>> listened() async {
      await pumpEventQueue();
      return subject.listened();
    }

    void play(PlaybackItem item) {
      for (final moment in PlaybackMoment.values) {
        sink.reached(item, moment);
      }
    }

    test('a play counts once', () async {
      play(a);
      expect(await listened(), [a.key]);
    });

    test('the same item played again does not count again', () async {
      play(a);
      play(b);
      play(a);
      expect(await listened(), [a.key, b.key]);
    });

    test('the last moment counts by itself', () async {
      sink.reached(a, PlaybackMoment.progressed);
      expect(await listened(), [a.key]);
    });
  }
}

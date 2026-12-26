import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/playback_queue.dart';

/// What [PlaybackQueueContract] tests: a queue and what is in it.
final class PlaybackQueueSubject {
  /// Creates a subject.
  const PlaybackQueueSubject({
    required this.queue,
    required this.items,
    required this.remove,
  });

  /// The queue, which leads from each of [items] to the one after it.
  final PlaybackQueue queue;

  /// Everything it has: three items at least, in the order they play.
  final List<PlaybackItem> items;

  /// Removes an item, as the host's data does.
  final FutureOr<void> Function(PlaybackItemKey key) remove;
}

/// What every [PlaybackQueue] does.
abstract final class PlaybackQueueContract {
  /// Declares the tests over the queues [create] makes.
  static void run(FutureOr<PlaybackQueueSubject> Function() create) {
    late PlaybackQueueSubject subject;
    late PlaybackQueue queue;
    late List<PlaybackItem> items;
    var told = 0;
    void hear() => told++;

    setUp(() async {
      subject = await create();
      queue = subject.queue..addListener(hear);
      items = subject.items;
      expect(items.length, greaterThanOrEqualTo(3));
    });
    tearDown(() => queue.removeListener(hear));

    /// Has the slot play [item], and what follows it fetched.
    Future<void> follow(
      PlaybackItem item, {
      PlaybackRepeat repeat = PlaybackRepeat.off,
    }) async {
      queue.follow(item, repeat: repeat);
      await pumpEventQueue();
    }

    PlaybackItem? after(
      PlaybackItem item,
      PlaybackStep step, {
      PlaybackRepeat repeat = PlaybackRepeat.off,
    }) => queue.neighbour(item.key, PlaybackMove(step, repeat: repeat));

    test('leads from an item to those beside it', () async {
      await follow(items[1]);
      expect(queue.contains(items[1].key), isTrue);
      expect(after(items[1], PlaybackStep.ended), items[2]);
      expect(after(items[1], PlaybackStep.next), items[2]);
      expect(after(items[1], PlaybackStep.previous), items[0]);
    });

    test('goes to its end, item by item, and no further', () async {
      for (final (i, item) in items.indexed) {
        await follow(item);
        final next = after(item, PlaybackStep.ended);
        expect(next, i + 1 < items.length ? items[i + 1] : null);
      }
      expect(
        queue.awaits(items.last.key, const PlaybackMove(PlaybackStep.ended)),
        isFalse,
      );
    });

    test('repeats one: the item itself where it ended, the one after it where '
        'the user asks', () async {
      const one = PlaybackRepeat.one;
      await follow(items[1], repeat: one);
      expect(after(items[1], PlaybackStep.ended, repeat: one), items[1]);
      expect(after(items[1], PlaybackStep.next, repeat: one), items[2]);
    });

    test('repeats all: the first comes after the last', () async {
      const all = PlaybackRepeat.all;
      await follow(items.last, repeat: all);
      expect(after(items.last, PlaybackStep.ended, repeat: all), items.first);
    });

    test('tells of an item that went, and leads past it', () async {
      await follow(items[1]);
      told = 0;
      await subject.remove(items[2].key);
      await pumpEventQueue();
      expect(told, greaterThan(0));
      expect(queue.contains(items[2].key), isFalse);
      expect(
        after(items[1], PlaybackStep.next),
        items.length > 3 ? items[3] : null,
      );
    });

    test('has no answer for an item it does not have', () async {
      await follow(items[1]);
      await subject.remove(items[2].key);
      await pumpEventQueue();
      expect(after(items[2], PlaybackStep.next), isNull);
      expect(
        queue.awaits(items[2].key, const PlaybackMove(PlaybackStep.next)),
        isFalse,
      );
    });

    test('tells nothing while it is followed', () {
      told = 0;
      queue.follow(items[1]);
      expect(told, 0);
    });

    test('tells nobody who asked to hear no more', () async {
      await follow(items[1]);
      queue.removeListener(hear);
      told = 0;
      await subject.remove(items[2].key);
      await pumpEventQueue();
      expect(told, 0);
    });
  }
}

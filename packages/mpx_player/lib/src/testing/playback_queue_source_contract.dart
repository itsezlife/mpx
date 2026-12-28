import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/playback_queue_policy.dart';
import 'package:mpx_player/src/shared/playback_queue_source.dart';

/// What [PlaybackQueueSourceContract] tests: a source and what is in it.
final class PlaybackQueueSourceSubject {
  /// Creates a subject.
  const PlaybackQueueSourceSubject({
    required this.source,
    required this.items,
    required this.add,
    required this.remove,
  });

  /// The source.
  final PlaybackQueueSource source;

  /// Everything it has: five items at least, oldest first.
  final List<PlaybackItem> items;

  /// Adds an item newer than all others, as the host's data does, and answers
  /// with it.
  final FutureOr<PlaybackItem> Function() add;

  /// Removes an item, as the host's data does.
  final FutureOr<void> Function(PlaybackItemKey key) remove;
}

/// What every [PlaybackQueueSource] does.
abstract final class PlaybackQueueSourceContract {
  /// Declares the tests over the sources [create] makes.
  static void run(FutureOr<PlaybackQueueSourceSubject> Function() create) {
    late PlaybackQueueSourceSubject subject;
    late PlaybackQueueSource source;
    late List<PlaybackItem> items;

    setUp(() async {
      subject = await create();
      source = subject.source;
      items = subject.items;
      expect(items.length, greaterThanOrEqualTo(5));
    });

    /// Goes from [from] to an end, two at a time.
    Future<List<PlaybackItem>> walk(
      PlaybackEnd towards, {
      PlaybackItemKey? from,
    }) async {
      final found = <PlaybackItem>[];
      var at = from;
      for (var pages = 0; pages <= items.length + 1; pages++) {
        final page = await source.page(
          PlaybackPageRequest(from: at, towards: towards, limit: 2),
        );
        expect(page.items.length, lessThanOrEqualTo(2));
        towards == PlaybackEnd.newest
            ? found.addAll(page.items)
            : found.insertAll(0, page.items);
        if (page.isEnd) return found;
        expect(
          page.items,
          isNotEmpty,
          reason: 'a page that is no end leads on',
        );
        at = switch (towards) {
          PlaybackEnd.newest => page.items.last.key,
          PlaybackEnd.oldest => page.items.first.key,
        };
      }
      fail('The pages never reach the end.');
    }

    test('a page has the nearest items, oldest first', () async {
      final newer = await source.page(
        PlaybackPageRequest(
          from: items[1].key,
          towards: PlaybackEnd.newest,
          limit: 2,
        ),
      );
      expect(newer.items, [items[2], items[3]]);
      final older = await source.page(
        PlaybackPageRequest(
          from: items[3].key,
          towards: PlaybackEnd.oldest,
          limit: 2,
        ),
      );
      expect(older.items, [items[1], items[2]]);
    });

    test('the pages reach each end, with nothing missing or twice', () async {
      expect(
        await walk(PlaybackEnd.newest, from: items.first.key),
        items.sublist(1),
      );
      expect(
        await walk(PlaybackEnd.oldest, from: items.last.key),
        items.sublist(0, items.length - 1),
      );
    });

    test('a page from no item starts at the other end', () async {
      expect(await walk(PlaybackEnd.newest), items);
      expect(await walk(PlaybackEnd.oldest), items);
    });

    test('nothing lies beyond the ends', () async {
      for (final (key, towards) in [
        (items.first.key, PlaybackEnd.oldest),
        (items.last.key, PlaybackEnd.newest),
      ]) {
        final page = await source.page(
          PlaybackPageRequest(from: key, towards: towards, limit: 5),
        );
        expect(page.items, isEmpty);
        expect(page.isEnd, isTrue);
      }
    });

    test('what is at hand lies next to the item, in order', () async {
      final page = await source.page(
        PlaybackPageRequest(
          from: items.first.key,
          towards: PlaybackEnd.newest,
          limit: items.length,
          onlyAtHand: true,
        ),
      );
      expect(page.items, items.skip(1).take(page.items.length));
      if (page.isEnd) expect(page.items, hasLength(items.length - 1));
    });

    test('knows which of two items is older', () {
      expect(source.compare(items[0], items[1]), isNegative);
      expect(source.compare(items[3], items[1]), isPositive);
      expect(source.compare(items[2], items[2]), 0);
    });

    test('tells of an item that came, and has it', () async {
      final told = <PlaybackSourceChange>[];
      source.addListener(told.add);
      final added = await subject.add();
      await pumpEventQueue();
      expect(told, [
        isA<PlaybackSourceChange$Put>().having((it) => it.item, 'item', added),
      ]);
      expect(source.compare(items.last, added), isNegative);
      expect(await walk(PlaybackEnd.newest, from: items.last.key), [added]);
    });

    test('tells of an item that went, and has it no more', () async {
      final told = <PlaybackSourceChange>[];
      source.addListener(told.add);
      await subject.remove(items[2].key);
      await pumpEventQueue();
      expect(told, [
        isA<PlaybackSourceChange$Removed>().having(
          (it) => it.key,
          'key',
          items[2].key,
        ),
      ]);
      expect(await walk(PlaybackEnd.newest, from: items[1].key), [
        ...items.skip(3),
      ]);
      expect(source.compare(items[1], items[2]), isNegative);
    });

    test('a page from an item that went throws nothing', () async {
      await subject.remove(items[2].key);
      final page = await source.page(
        PlaybackPageRequest(
          from: items[2].key,
          towards: PlaybackEnd.newest,
          limit: 2,
        ),
      );
      expect(page.items, anyOf(isEmpty, [items[3], items[4]]));
    });

    test('tells nobody who asked to hear no more', () async {
      final told = <PlaybackSourceChange>[];
      source
        ..addListener(told.add)
        ..removeListener(told.add);
      await subject.add();
      await pumpEventQueue();
      expect(told, isEmpty);
    });
  }
}

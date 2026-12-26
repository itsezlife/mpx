import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

import 'shared_player_bench.dart';

/// A queue over a fake source of the voices or songs `0`, `1` and so on,
/// oldest first.
final class _Bench {
  _Bench(
    int count, {
    PlaybackQueueRules rules = const PlaybackQueueRules(),
    bool isMusic = false,
    PlaybackStart start = PlaybackStart.pressed,
    Set<int> listened = const {},
  }) : make = isMusic
           ? SharedPlayerBench.musicItem
           : SharedPlayerBench.voiceItem {
    source = FakePlaybackQueueSource([
      for (var i = 0; i < count; i++)
        listened.contains(i)
            ? SharedPlayerBench.voiceItem('$i', isListened: true)
            : item(i),
    ]);
    queue = PlaybackSourceQueue(
      source,
      policy: PlaybackQueuePolicy(voice: rules, music: rules),
      start: start,
    );
    take();
  }

  final PlaybackItem Function(String id) make;
  late final FakePlaybackQueueSource source;
  late final PlaybackSourceQueue queue;
  int told = 0;
  PlaybackOrder order = PlaybackOrder.normal;
  PlaybackRepeat repeat = PlaybackRepeat.off;

  void _hear() => told++;
  void take() => queue.addListener(_hear);
  void leave() => queue.removeListener(_hear);

  PlaybackItem item(int id) => make('$id');

  Future<void> at(int id) async {
    follow(id);
    await pumpEventQueue();
  }

  void follow(int id) => queue.follow(item(id), order: order, repeat: repeat);

  PlaybackMove _move(PlaybackStep step, Duration position) =>
      PlaybackMove(step, order: order, repeat: repeat, position: position);

  String? leads(
    int from,
    PlaybackStep step, {
    Duration position = Duration.zero,
  }) => queue.neighbour(item(from).key, _move(step, position))?.key.id;

  bool waits(int from, PlaybackStep step) =>
      queue.awaits(item(from).key, _move(step, Duration.zero));

  List<String> get held => [for (final item in queue.items) item.key.id];
}

/// One case per row of the queue's table, named by it.
void main() {
  const ended = PlaybackStep.ended;
  const next = PlaybackStep.next;
  const previous = PlaybackStep.previous;
  const reach = PlaybackReach(page: 3, margin: 2);
  const small = PlaybackQueueRules(reach: reach);

  test('Q-01 and Q-07 leads to the item beside, held around its own', () async {
    final bench = _Bench(20, rules: small);
    await bench.at(10);
    expect(bench.held, ['7', '8', '9', '10', '11', '12', '13']);
    expect(bench.leads(10, ended), '11');
    expect(bench.leads(10, next), '11');
    expect(bench.leads(10, previous), '9');
    expect(bench.queue.contains(bench.item(7).key), isTrue);
    expect(bench.queue.contains(bench.item(6).key), isFalse);
    expect(bench.told, greaterThan(0));
  });

  group('Q-08 more is asked for once fewer than the margin are left', () {
    test('ahead and behind', () async {
      final bench = _Bench(20, rules: small);
      await bench.at(10);
      bench.source.requests.clear();
      await bench.at(11);
      expect(bench.source.requests, isEmpty);
      await bench.at(12);
      expect(bench.held.last, '16');
      expect(bench.held.first, '7');
      expect(bench.source.requests, hasLength(1));
      await bench.at(8);
      expect(bench.held.first, '4');
    });

    test('not past the ends of the list', () async {
      final bench = _Bench(3, rules: small);
      await bench.at(1);
      expect(bench.held, ['0', '1', '2']);
      bench.source.requests.clear();
      await bench.at(2);
      expect(bench.source.requests, isEmpty);
    });

    test('a small page is followed by another', () async {
      final bench = _Bench(
        20,
        rules: const PlaybackQueueRules(
          reach: PlaybackReach(page: 1, margin: 3),
        ),
      );
      await bench.at(10);
      expect(bench.held, ['7', '8', '9', '10', '11', '12', '13']);
    });

    test('one question at a time for an end', () async {
      final bench = _Bench(20, rules: small);
      bench.source.hold();
      bench
        ..follow(10)
        ..follow(10);
      expect(bench.source.requests, hasLength(2));
      bench.source.letGo();
      await pumpEventQueue();
      expect(bench.held, hasLength(7));
    });
  });

  group('V-22 what is at hand comes first', () {
    test('then pages, each side', () async {
      final bench = _Bench(
        40,
        rules: const PlaybackQueueRules(
          reach: PlaybackReach(atHand: 5, page: 3, margin: 2),
        ),
      );
      bench.source.atHand = {for (var i = 9; i < 40; i++) bench.item(i).key};
      await bench.at(10);
      expect(bench.held.last, '15');
      expect(bench.held.first, '6');
      expect(bench.source.requests.map((it) => (it.limit, it.onlyAtHand)), [
        (5, true),
        (5, true),
        (3, false),
      ]);
    });

    test('and nothing more without pages', () async {
      final bench = _Bench(
        40,
        rules: const PlaybackQueueRules(reach: PlaybackReach(atHand: 5)),
      );
      await bench.at(10);
      await bench.at(15);
      expect(bench.held.last, '15');
      expect(bench.leads(15, ended), isNull);
      expect(bench.waits(15, ended), isFalse);
      expect(bench.source.requests, hasLength(2));
    });
  });

  group('Q-01 the window ends', () {
    test('the page under way is waited for, and told of', () async {
      final bench = _Bench(20, rules: small);
      bench.source.hold();
      bench.follow(10);
      expect(bench.leads(10, ended), isNull);
      expect(bench.waits(10, ended), isTrue);
      expect(bench.told, 0);
      bench.source.letGo();
      await pumpEventQueue();
      expect(bench.waits(10, ended), isFalse);
      expect(bench.leads(10, ended), '11');
      expect(bench.told, greaterThan(0));
    });

    test('a page not under way yet is asked for', () async {
      final bench = _Bench(20, rules: small);
      await bench.at(10);
      expect(bench.leads(13, next), isNull);
      expect(bench.waits(13, next), isTrue);
      await pumpEventQueue();
      expect(bench.leads(13, next), '14');
    });

    test('at the end of the list there is nothing to wait for', () async {
      final bench = _Bench(3, rules: small);
      await bench.at(2);
      expect(bench.leads(2, ended), isNull);
      expect(bench.waits(2, ended), isFalse);
      expect(bench.waits(0, previous), isFalse);
    });

    test('nor beside an item it does not hold', () async {
      final bench = _Bench(20, rules: small);
      await bench.at(10);
      expect(bench.waits(1, next), isFalse);
    });
  });

  group('Q-09 the source fails', () {
    test('nothing is waited for, and it is told', () async {
      final bench = _Bench(20, rules: small);
      bench.source.failNext = Exception('no network');
      bench.follow(10);
      await pumpEventQueue();
      expect(bench.held, ['10', '11', '12', '13']);
      bench.source.failNext = Exception('no network');
      await bench.at(13);
      expect(bench.waits(13, ended), isFalse);
      expect(bench.leads(13, ended), isNull);
    });

    test('the failure is reported', () async {
      final events = RecordingDiagnostics.install();
      final bench = _Bench(20, rules: small);
      final error = bench.source.failNext = Exception('no network');
      await bench.at(10);
      expect(events.events, [
        isMpxEvent(
          level: MpxEventLevel.warning,
          op: PlayerOp.pageNotRead,
          error: error,
        ),
      ]);
      expect(events.events.single.stackTrace, isNotNull);
    });

    test('the next item is a new try', () async {
      final bench = _Bench(20, rules: small);
      await bench.at(10);
      bench.source.failNext = Exception('no network');
      await bench.at(12);
      expect(bench.held.last, '13');
      await bench.at(13);
      expect(bench.held.last, '16');
    });
  });

  test('Q-02 repeat one: itself at its end, the next when asked', () async {
    final bench = _Bench(3, rules: small)..repeat = PlaybackRepeat.one;
    await bench.at(1);
    expect(bench.leads(1, ended), '1');
    expect(bench.leads(1, next), '2');
    expect(bench.leads(1, previous), '0');
    expect(bench.leads(2, ended), '2');
  });

  test('Q-03 a kind that does not go on by itself', () async {
    final bench = _Bench(3, rules: small.copyWith(goesOn: false));
    await bench.at(1);
    expect(bench.leads(1, ended), isNull);
    expect(bench.waits(1, ended), isFalse);
    expect(bench.leads(1, next), '2');
    bench.repeat = PlaybackRepeat.one;
    expect(bench.leads(1, ended), '1');
  });

  test('Q-06 previous starts over past the time, strictly', () async {
    const five = Duration(seconds: 5);
    final bench = _Bench(3, rules: small.copyWith(restartsPast: () => five));
    await bench.at(1);
    expect(bench.leads(1, previous, position: five), '0');
    expect(
      bench.leads(
        1,
        previous,
        position: five + const Duration(milliseconds: 1),
      ),
      '1',
    );
    expect(bench.leads(1, next, position: five * 2), '2');
    final never = _Bench(3, rules: small);
    await never.at(1);
    expect(never.leads(1, previous, position: five * 100), '0');
  });

  group('Q-04 and Q-05 round the ends of a list held whole', () {
    test('repeat all: at the end and when asked', () async {
      final bench = _Bench(3, rules: small)..repeat = PlaybackRepeat.all;
      await bench.at(1);
      expect(bench.leads(2, ended), '0');
      expect(bench.leads(2, next), '0');
      expect(bench.leads(0, previous), '2');
    });

    test('no repeat: only the user goes round, and only by the rule', () async {
      final wraps = _Bench(3, rules: small.copyWith(wrapsWhenAsked: true));
      await wraps.at(1);
      expect(wraps.leads(2, ended), isNull);
      expect(wraps.leads(2, next), '0');
      expect(wraps.leads(0, previous), '2');
      final stops = _Bench(3, rules: small);
      await stops.at(1);
      expect(stops.leads(2, next), isNull);
      expect(stops.leads(0, previous), isNull);
    });

    test('a list of one item is that item again', () async {
      final bench = _Bench(1, rules: small)..repeat = PlaybackRepeat.all;
      await bench.at(0);
      expect(bench.leads(0, ended), '0');
    });

    test('a looped list goes round whatever repeats', () async {
      final source = FakePlaybackQueueSource([
        for (final id in ['0', '1']) SharedPlayerBench.musicItem(id),
      ]);
      final queue = PlaybackSourceQueue(source, isLooped: true)
        ..addListener(() {})
        ..follow(source.items.last);
      await pumpEventQueue();
      expect(
        queue.neighbour(source.items.last.key, const PlaybackMove(ended)),
        source.items.first,
      );
    });

    test('what was at hand is a list of its own without pages', () async {
      final bench = _Bench(
        40,
        rules: const PlaybackQueueRules(
          reach: PlaybackReach(atHand: 2),
          wrapsWhenAsked: true,
        ),
      );
      await bench.at(10);
      await bench.at(12);
      await bench.at(8);
      expect(bench.leads(12, next), '8');
    });
  });

  group('Q-04 round the ends of a list longer than the window', () {
    test('the other end is fetched as the end comes near', () async {
      final bench = _Bench(20, rules: small)..repeat = PlaybackRepeat.all;
      await bench.at(16);
      expect(bench.source.requests.where((it) => it.from == null), isEmpty);
      await bench.at(19);
      expect(bench.leads(19, ended), '0');
      expect(bench.source.requests.last.from, isNull);
      expect(bench.queue.contains(bench.item(0).key), isTrue);
      await bench.at(0);
      expect(bench.held, ['0', '1', '2']);
      expect(bench.leads(0, ended), '1');
      expect(bench.leads(0, previous), '19');
      expect(bench.queue.contains(bench.item(19).key), isTrue);
    });

    test('the other way too', () async {
      final bench = _Bench(20, rules: small)..repeat = PlaybackRepeat.all;
      await bench.at(0);
      expect(bench.leads(0, previous), '19');
      await bench.at(19);
      expect(bench.leads(19, previous), '18');
    });

    test('is waited for', () async {
      final bench = _Bench(20, rules: small.copyWith(wrapsWhenAsked: true));
      await bench.at(17);
      bench.source.hold();
      bench.follow(19);
      expect(bench.leads(19, next), isNull);
      expect(bench.waits(19, next), isTrue);
      expect(bench.waits(19, ended), isFalse);
      bench.source.letGo();
      await pumpEventQueue();
      expect(bench.leads(19, next), '0');
    });

    test('is not fetched when nothing goes round', () async {
      final bench = _Bench(20, rules: small);
      await bench.at(19);
      expect(bench.source.requests.where((it) => it.from == null), isEmpty);
    });

    test('the two parts become one where they meet', () async {
      final bench = _Bench(8, rules: small)..repeat = PlaybackRepeat.all;
      await bench.at(7);
      expect(bench.held, ['4', '5', '6', '7']);
      await bench.at(0);
      await bench.at(1);
      expect(bench.held, ['0', '1', '2', '3', '4', '5', '6', '7']);
      expect(bench.leads(3, next), '4');
      expect(bench.leads(7, next), '0');
      final asked = bench.source.requests.length;
      await bench.at(7);
      expect(bench.source.requests, hasLength(asked));
    });
  });

  group('Q-10 an item came', () {
    test('at the end it joins, and is next', () async {
      final bench = _Bench(3, rules: small);
      await bench.at(2);
      final told = bench.told;
      bench.source.put(bench.item(3));
      expect(bench.leads(2, ended), '3');
      expect(bench.told, greaterThan(told));
    });

    test('past an open end it is left to the pages', () async {
      final bench = _Bench(20, rules: small);
      await bench.at(10);
      bench.source.put(bench.item(20));
      expect(bench.held.last, '13');
      await bench.at(13);
      expect(bench.held, containsAllInOrder(['13', '14', '15', '16']));
      expect(bench.held, isNot(contains('20')));
    });

    test('between two it takes its place', () async {
      final bench = _Bench(4, rules: small);
      bench.source.remove(bench.item(2).key);
      await bench.at(1);
      expect(bench.held, ['0', '1', '3']);
      bench.source.items = [for (var i = 0; i < 4; i++) bench.item(i)];
      bench.source.tell(PlaybackSourceChange.put(bench.item(2)));
      expect(bench.held, ['0', '1', '2', '3']);
    });

    test('one it has is replaced', () async {
      final bench = _Bench(3, rules: small);
      await bench.at(0);
      bench.source.put(SharedPlayerBench.voiceItem('1', needsWhole: true));
      expect(bench.held, ['0', '1', '2']);
      expect(bench.queue.items[1].needsWhole, isTrue);
    });
  });

  test('Q-11 an item went: it is gone, its neighbour is next', () async {
    final bench = _Bench(4, rules: small);
    await bench.at(1);
    final told = bench.told;
    bench.source.remove(bench.item(2).key);
    expect(bench.leads(1, ended), '3');
    expect(bench.queue.contains(bench.item(2).key), isFalse);
    expect(bench.told, greaterThan(told));
    bench.source.remove(bench.item(1).key);
    expect(bench.queue.contains(bench.item(1).key), isFalse);
  });

  group('Q-12 the list changed while a page came', () {
    test('an item that went is not brought back', () async {
      final bench = _Bench(20, rules: small);
      bench.source.hold();
      bench.follow(10);
      bench.source
        ..remove(bench.item(12).key)
        ..letGo();
      await pumpEventQueue();
      expect(bench.held, ['7', '8', '9', '10', '11', '13', '14']);
    });

    test('an item that came is not lost', () async {
      final bench = _Bench(3, rules: small);
      bench.source.hold();
      bench.follow(1);
      bench.source
        ..put(bench.item(3))
        ..letGo();
      await pumpEventQueue();
      expect(bench.held, ['0', '1', '2', '3']);
    });
  });

  test('Q-10 past what was at hand, with more beyond, it stays out', () async {
    final bench = _Bench(
      20,
      rules: const PlaybackQueueRules(reach: PlaybackReach(atHand: 3)),
    );
    await bench.at(10);
    bench.source.put(bench.item(20));
    expect(bench.held.last, '13');
    await bench.at(13);
    expect(bench.waits(13, ended), isFalse);
  });

  test('Q-09 a page that leads nowhere is not asked for for ever', () async {
    final bench = _Bench(20, rules: small);
    bench.source.answerNext = const PlaybackPage([], isEnd: false);
    await bench.at(18).timeout(const Duration(seconds: 1));
    expect(bench.held, ['18', '19']);
    expect(bench.waits(18, previous), isFalse);
  });

  group('Q-20 the slot leaves the queue', () {
    test('the source is no longer listened to', () async {
      final bench = _Bench(3, rules: small);
      expect(bench.source.isHeard, isTrue);
      bench.leave();
      expect(bench.source.isHeard, isFalse);
    });

    test('taken up again, the window starts anew', () async {
      final bench = _Bench(4, rules: small);
      await bench.at(1);
      bench.leave();
      bench.source.remove(bench.item(2).key);
      bench.take();
      await bench.at(1);
      expect(bench.held, ['0', '1', '3']);
    });
  });

  group('Q-13 listened items', () {
    _Bench raised(
      PlaybackListened rule, {
      PlaybackStart start = PlaybackStart.raised,
      Set<int> listened = const {2, 3},
      int count = 6,
    }) => _Bench(
      count,
      rules: small.copyWith(listened: {PlaybackStart.raised: rule}),
      start: start,
      listened: listened,
    );

    test('are passed over', () async {
      final bench = raised(PlaybackListened.passesOver);
      await bench.at(1);
      expect(bench.leads(1, ended), '4');
      expect(bench.leads(1, next), '4');
    });

    test('or end the queue', () async {
      final bench = raised(PlaybackListened.endsAt);
      await bench.at(0);
      expect(bench.leads(0, ended), '1');
      expect(bench.leads(1, ended), isNull);
      expect(bench.waits(1, ended), isFalse);
    });

    test('play in a queue started by a press', () async {
      final bench = raised(
        PlaybackListened.passesOver,
        start: PlaybackStart.pressed,
      );
      await bench.at(1);
      expect(bench.leads(1, ended), '2');
    });

    test('one that was played from this queue stays', () async {
      final bench = raised(PlaybackListened.passesOver, listened: {});
      await bench.at(1);
      await bench.at(2);
      bench.source.put(SharedPlayerBench.voiceItem('1', isListened: true));
      expect(bench.leads(2, previous), '1');
    });

    test('pages of nothing else are gone through', () async {
      final bench = raised(
        PlaybackListened.passesOver,
        listened: {for (var i = 2; i < 17; i++) i},
        count: 20,
      );
      await bench.at(1);
      expect(bench.leads(1, ended), '17');
    });

    test('round the end the first unlistened one is next', () async {
      final bench = raised(
        PlaybackListened.passesOver,
        listened: {0, 1},
        count: 5,
      )..repeat = PlaybackRepeat.all;
      await bench.at(3);
      expect(bench.leads(4, ended), '2');
    });

    test('a list of nothing else ends, also when it goes round', () async {
      final bench = raised(
        PlaybackListened.passesOver,
        listened: {0, 1, 2},
        count: 3,
      )..repeat = PlaybackRepeat.all;
      await bench.at(1);
      expect(bench.leads(1, ended), '1');
    });

    test('per preset: only a raise on Android', () async {
      for (final (policy, start, expected) in [
        (PlaybackQueuePolicy.$Android, PlaybackStart.raised, 'c'),
        (PlaybackQueuePolicy.$Android, PlaybackStart.pressed, 'b'),
        (PlaybackQueuePolicy.$IOS, PlaybackStart.raised, 'b'),
        (PlaybackQueuePolicy.$Desktop, PlaybackStart.raised, 'b'),
        (PlaybackQueuePolicy.$Web, PlaybackStart.raised, 'b'),
      ]) {
        final source = FakePlaybackQueueSource([
          SharedPlayerBench.voiceItem('a'),
          SharedPlayerBench.voiceItem('b', isListened: true),
          SharedPlayerBench.voiceItem('c'),
        ]);
        final a = source.items.first;
        final queue = PlaybackSourceQueue(source, policy: policy, start: start)
          ..addListener(() {})
          ..follow(a);
        await pumpEventQueue();
        final led = queue.neighbour(a.key, const PlaybackMove(ended));
        expect(led?.key.id, expected);
      }
    });
  });

  group('Q-14 the way next leads', () {
    test('by the rule, and swapped when reversed', () async {
      final older = _Bench(
        20,
        rules: small.copyWith(next: PlaybackEnd.oldest),
        isMusic: true,
      );
      await older.at(10);
      expect(older.leads(10, ended), '9');
      expect(older.leads(10, previous), '11');
      older.order = PlaybackOrder.reversed;
      await older.at(10);
      expect(older.leads(10, ended), '11');
      expect(older.leads(10, previous), '9');
    });

    test('each slot by its own rules', () async {
      final songs = [
        for (final id in ['a', 'b', 'c']) SharedPlayerBench.musicItem(id),
      ];
      final queue = PlaybackSourceQueue(
        FakePlaybackQueueSource(songs),
        policy: PlaybackQueuePolicy.$Android,
      )..follow(songs[1]);
      await pumpEventQueue();
      expect(
        queue.neighbour(songs[1].key, const PlaybackMove(ended)),
        songs[0],
      );
    });
  });

  group('shuffled', () {
    _Bench shuffled(
      int count, {
      PlaybackShuffle rule = const PlaybackShuffle(),
    }) =>
        _Bench(count, rules: small.copyWith(shuffle: rule), isMusic: true)
          ..order = PlaybackOrder.shuffled;

    /// Plays on from [from] until nothing follows, [most] times at most.
    Future<List<String>> run(_Bench bench, int from, {int most = 100}) async {
      final played = ['$from'];
      await bench.at(from);
      while (played.length <= most) {
        final id = bench.leads(int.parse(played.last), ended);
        if (id == null) break;
        played.add(id);
        await bench.at(int.parse(id));
      }
      return played;
    }

    test('Q-15 every item of the list once, from its own', () async {
      final bench = shuffled(20);
      final played = await run(bench, 10);
      expect(played.first, '10');
      expect(played, unorderedEquals([for (var i = 0; i < 20; i++) '$i']));
      expect(played, isNot([for (var i = 10; i < 20; i++) '$i']));
      expect(bench.waits(int.parse(played.last), ended), isFalse);
    });

    test('Q-15 draws from no more than its reach', () async {
      final bench = shuffled(100, rule: const PlaybackShuffle(reach: 12));
      await bench.at(50);
      expect(bench.held, hasLength(lessThanOrEqualTo(14)));
      expect(bench.held, hasLength(greaterThanOrEqualTo(12)));
    });

    test('Q-15 a new item joins the end, the order drawn stays', () async {
      final bench = shuffled(5);
      await bench.at(2);
      final second = bench.leads(2, ended)!;
      bench.source.put(bench.item(5));
      expect(bench.leads(2, ended), second);
      final played = await run(bench, 2);
      expect(played, hasLength(6));
      expect(played.last, '5');
    });

    test('Q-15 waits while there is nothing to draw from', () async {
      final bench = shuffled(5);
      bench.source.hold();
      bench.follow(2);
      expect(bench.leads(2, ended), isNull);
      expect(bench.waits(2, ended), isTrue);
      bench.source.letGo();
      await pumpEventQueue();
      expect(bench.leads(2, ended), isNotNull);
    });

    test('Q-15 an item that went is not played', () async {
      final bench = shuffled(5);
      await bench.at(2);
      final second = bench.leads(2, ended)!;
      bench.source.remove(bench.item(int.parse(second)).key);
      expect(bench.leads(2, ended), isNot(second));
      expect(await run(bench, 2), hasLength(4));
    });

    test('Q-15 back in order it goes on from its item', () async {
      final bench = shuffled(5);
      await bench.at(2);
      bench.order = PlaybackOrder.normal;
      await bench.at(2);
      expect(bench.leads(2, ended), '3');
    });

    test('Q-16 a new round in the same order', () async {
      final bench = shuffled(6)..repeat = PlaybackRepeat.all;
      final played = await run(bench, 0, most: 12);
      expect(played.sublist(6, 12), played.sublist(0, 6));
    });

    test('Q-16 or drawn anew, the last heard far apart', () async {
      final bench = shuffled(12, rule: const PlaybackShuffle(newRoundApart: 5))
        ..repeat = PlaybackRepeat.all;
      final played = await run(bench, 0, most: 35);
      final first = played.sublist(0, 12);
      final second = played.sublist(12, 24);
      expect(second, unorderedEquals(first));
      expect(second, isNot(first));
      expect(second.sublist(7), first.sublist(7));
      expect(played.sublist(24, 36), unorderedEquals(first));
    });

    test('Q-17 previous is the one played before', () async {
      final bench = shuffled(9);
      final played = await run(bench, 4, most: 3);
      expect(played, hasLength(4));
      expect(bench.leads(int.parse(played[3]), previous), played[2]);
      await bench.at(int.parse(played[2]));
      expect(bench.leads(int.parse(played[2]), previous), played[1]);
      expect(bench.leads(int.parse(played[2]), next), played[3]);
      expect(bench.leads(4, previous), isNull);
    });

    test('Q-18 a picked item leads back to the one left', () async {
      final bench = shuffled(9);
      await bench.at(4);
      final second = bench.leads(4, ended)!;
      final picked = [
        for (var i = 0; i < 9; i++) i,
      ].firstWhere((id) => id != 4 && '$id' != second);
      await bench.at(picked);
      expect(bench.leads(picked, previous), '4');
      expect(bench.leads(picked, next), second);
    });
  });

  group('a view of the queue', () {
    test('asks for more, page after page', () async {
      final bench = _Bench(20, rules: small);
      await bench.at(10);
      expect(bench.queue.sideOf(PlaybackEnd.newest), PlaybackSide.open);
      bench.queue.loadMore(PlaybackEnd.newest);
      expect(bench.queue.sideOf(PlaybackEnd.newest), PlaybackSide.loading);
      await pumpEventQueue();
      expect(bench.held.last, '16');
      expect(bench.held.first, '7');
      bench.queue.loadMore(PlaybackEnd.newest);
      await pumpEventQueue();
      expect(bench.held.last, '19');
      expect(bench.queue.sideOf(PlaybackEnd.newest), PlaybackSide.end);
      bench.queue.loadMore(PlaybackEnd.newest);
      expect(bench.queue.sideOf(PlaybackEnd.newest), PlaybackSide.end);
    });

    test('hears of a failure, and tries again', () async {
      final bench = _Bench(20, rules: small);
      await bench.at(10);
      bench.source.failNext = Exception('no network');
      final told = bench.told;
      bench.queue.loadMore(PlaybackEnd.newest);
      await pumpEventQueue();
      expect(bench.queue.sideOf(PlaybackEnd.newest), PlaybackSide.failed);
      expect(bench.told, greaterThan(told));
      bench.queue.loadMore(PlaybackEnd.newest);
      await pumpEventQueue();
      expect(bench.held.last, '16');
    });
  });
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/playback_queue.dart';
import 'package:mpx_player/src/shared/playback_slot_state.dart';
import 'package:mpx_player/src/shared/shared_player.dart';

/// What [SharedPlayerContract] tests: a new player, items it can play, and one
/// it cannot.
final class SharedPlayerSubject {
  /// Creates a subject. All items are of the owner `here` and longer than ten
  /// seconds.
  const SharedPlayerSubject({
    required this.player,
    required this.voices,
    required this.song,
    required this.unplayable,
    required this.end,
  });

  /// The player, whose policy lets a slot go on when its owner is left and
  /// empties the voice slot after its queue.
  final SharedPlayer player;

  /// Three voices.
  final List<PlaybackItem> voices;

  /// Music.
  final PlaybackItem song;

  /// An item nothing plays.
  final PlaybackItem unplayable;

  /// Brings the item of a slot to its end.
  final void Function(PlaybackSlot slot) end;
}

/// What every [SharedPlayer] does, whatever its policy and its platform.
abstract final class SharedPlayerContract {
  /// Declares the tests over the players [create] makes.
  static void run(FutureOr<SharedPlayerSubject> Function() create) {
    late SharedPlayerSubject subject;
    late SharedPlayer player;
    late PlaybackItem a;
    late PlaybackItem b;
    late PlaybackItem c;

    setUp(() async {
      subject = await create();
      player = subject.player;
      [a, b, c] = subject.voices;
    });
    tearDown(() => player.dispose());

    PlaybackSlotState voice() => player.voice.state.value;
    PlaybackSlotState music() => player.music.state.value;

    Future<void> start(PlaybackItem item, {PlaybackQueue? queue}) async {
      player.play(item, queue: queue);
      await pumpEventQueue();
    }

    test('starts with both slots empty', () {
      expect(voice(), isA<PlaybackSlotState$Empty>());
      expect(music(), isA<PlaybackSlotState$Empty>());
      expect(player.foremost.value, isNull);
      expect(player.refusal.value, isNull);
    });

    test('plays an item in the slot of its kind', () async {
      player.play(a);
      expect(voice().item, a);
      expect(voice().isOn, isTrue);
      await pumpEventQueue();
      expect(voice(), isA<PlaybackSlotState$Playing>());
      expect(music().item, isNull);
    });

    test('plays from where it is asked to', () async {
      player.play(a, startAt: const Duration(seconds: 7));
      await pumpEventQueue();
      expect(
        player.voice.position,
        greaterThanOrEqualTo(const Duration(seconds: 7)),
      );
    });

    test('pauses, and plays on from there', () async {
      await start(a);
      player.voice
        ..seekTo(const Duration(seconds: 5))
        ..pause();
      expect(voice(), isA<PlaybackSlotState$Paused>());
      expect(voice().isOn, isFalse);
      await start(a);
      expect(voice(), isA<PlaybackSlotState$Playing>());
      expect(
        player.voice.position,
        greaterThanOrEqualTo(const Duration(seconds: 5)),
      );
    });

    test('commands without an item do nothing', () {
      player.voice
        ..play()
        ..pause()
        ..seekTo(const Duration(seconds: 1))
        ..holdPosition(pauses: true)
        ..releasePosition(plays: true)
        ..scan(4)
        ..next()
        ..previous()
        ..close();
      expect(voice(), isA<PlaybackSlotState$Empty>());
      expect(player.voice.position, Duration.zero);
    });

    test('a seek is told, and none leads before the beginning', () async {
      await start(a);
      player.voice.pause();
      var told = 0;
      player.voice.state.addListener(() => told++);
      player.voice.seekTo(const Duration(seconds: 3));
      expect(told, 1);
      player.voice.seekTo(const Duration(seconds: -3));
      expect(player.voice.position, Duration.zero);
    });

    test('a hold of the position shows no pause', () async {
      await start(a);
      player.voice.holdPosition(pauses: true);
      expect(voice().isOn, isTrue);
      player.voice.releasePosition();
      expect(voice().isOn, isTrue);
      player.voice
        ..pause()
        ..holdPosition(pauses: true)
        ..releasePosition(plays: true);
      expect(voice().isOn, isTrue);
    });

    test(
      'speed, repeat and order are the slot\'s, for this item and the next',
      () async {
        player.voice
          ..setSpeed(1.5)
          ..setRepeat(PlaybackRepeat.all)
          ..setOrder(PlaybackOrder.reversed);
        expect(voice().order, PlaybackOrder.reversed);
        await start(a);
        await start(b);
        expect(voice().speed, 1.5);
        expect(voice().repeat, PlaybackRepeat.all);
        expect(voice().order, PlaybackOrder.reversed);
        expect(music().order, PlaybackOrder.normal);
        expect(music().speed, 1);
        player.voice.scan(4);
        expect(voice().speed, 1.5);
      },
    );

    test('goes through its queue, by itself and when asked', () async {
      await start(a, queue: PlaybackList([a, b, c]));
      expect((voice() as PlaybackSlotState$Holding).hasNext, isTrue);
      expect((voice() as PlaybackSlotState$Holding).hasPrevious, isFalse);
      subject.end(player.voice);
      await pumpEventQueue();
      expect(voice().item, b);
      expect(voice().isOn, isTrue);
      player.voice.next();
      expect(voice().item, c);
      player.voice.next();
      expect(voice().item, c);
      player.voice.previous();
      expect(voice().item, b);
    });

    test('a speed is rounded, and the last other than 1 known', () {
      expect(player.voice.otherSpeed, player.policy.speeds.other);
      player.voice.setSpeed(1.4999);
      expect(voice().speed, 1.5);
      player.voice.setSpeed(1);
      expect(voice().speed, 1);
      expect(player.voice.otherSpeed, 1.5);
      expect(player.music.otherSpeed, player.policy.speeds.other);
    });

    test('shows the queue it plays from, and tells it where it is', () async {
      expect(player.voice.queue.value, isNull);
      final queue = _FollowedQueue([a, b, c]);
      player.voice.setOrder(PlaybackOrder.reversed);
      await start(a, queue: queue);
      expect(player.voice.queue.value, queue);
      player.voice.next();
      await pumpEventQueue();
      expect(queue.followed, [
        (a, PlaybackOrder.reversed),
        (b, PlaybackOrder.reversed),
      ]);
      player.voice.close();
      expect(player.voice.queue.value, isNull);
    });

    test('waits at the end for what its queue still fetches', () async {
      final queue = _FollowedQueue([a])..isAwaited = true;
      await start(a, queue: queue);
      subject.end(player.voice);
      await pumpEventQueue();
      expect(voice(), isA<PlaybackSlotState$Loading>());
      expect(voice().item, a);
      queue
        ..isAwaited = false
        ..items = [a, b];
      await pumpEventQueue();
      expect(voice().item, b);
      expect(voice().isOn, isTrue);
    });

    test('is empty after its queue', () async {
      await start(a);
      subject.end(player.voice);
      await pumpEventQueue();
      expect(voice(), isA<PlaybackSlotState$Empty>());
    });

    test('an item its queue lost leaves, another does not matter', () async {
      final queue = PlaybackList([a, b]);
      await start(a, queue: queue);
      queue.items = [a];
      expect(voice().item, a);
      queue.items = [];
      expect(voice(), isA<PlaybackSlotState$Empty>());
    });

    test('a closed slot stays empty', () async {
      final queue = PlaybackList([a, b]);
      await start(a, queue: queue);
      player.voice.close();
      expect(voice(), isA<PlaybackSlotState$Empty>());
      queue.items = [b];
      player.voice
        ..next()
        ..play();
      await pumpEventQueue();
      expect(voice(), isA<PlaybackSlotState$Empty>());
    });

    test('the voice is the foremost while there is one', () async {
      await start(subject.song);
      expect(player.foremost.value, player.music);
      await start(a);
      expect(player.foremost.value, player.voice);
      player.voice.close();
      expect(
        player.foremost.value,
        music().item == null ? isNull : player.music,
      );
    });

    test('an item it cannot play is refused, each time anew', () async {
      expect(player.canPlay(a), isTrue);
      expect(player.canPlay(subject.unplayable), isFalse);
      await start(a);
      final told = <PlaybackRefusal?>[];
      player.refusal.addListener(() => told.add(player.refusal.value));
      player
        ..play(subject.unplayable)
        ..play(subject.unplayable);
      expect(told.map((refusal) => refusal?.item), [
        subject.unplayable,
        subject.unplayable,
      ]);
      expect(told.first?.problem, PlaybackProblem.unplayable);
      expect(voice().item, a);
      await start(b);
      expect(player.refusal.value, isNull);
    });

    test('a watched item is told of itself alone', () async {
      final ofA = player.watch(a.key);
      final ofB = player.watch(b.key);
      var toldA = 0;
      var toldB = 0;
      void hearA() => toldA++;
      ofA.addListener(hearA);
      ofB.addListener(() => toldB++);
      await start(a);
      expect(ofA.value, voice());
      expect(ofB.value, isA<PlaybackSlotState$Empty>());
      expect(toldA, greaterThan(0));
      expect(toldB, 0);
      await start(b);
      expect(ofA.value, isA<PlaybackSlotState$Empty>());
      expect(ofB.value.item, b);
      ofA.removeListener(hearA);
      toldA = 0;
      await start(a);
      expect(toldA, 0);
      expect(player.watch(a.key).value.item, a);
    });

    test('a new level is heard, a mute keeps it', () {
      player
        ..setVolume(0.5)
        ..setMuted(muted: true);
      expect(player.volume.value.level, 0.5);
      expect(player.volume.value.isMuted, isTrue);
      player.setVolume(0.25);
      expect(player.volume.value.level, 0.25);
      expect(player.volume.value.isMuted, isFalse);
      player.setVolume(100);
      expect(player.volume.value.level, lessThanOrEqualTo(2));
    });

    test('plays on when its owner is left', () async {
      await start(a);
      player.leaveOwner('here');
      expect(voice().isOn, isTrue);
    });

    test('does nothing once disposed', () async {
      player.dispose();
      await start(a);
      expect(voice(), isA<PlaybackSlotState$Empty>());
    });
  }
}

final class _FollowedQueue extends ChangeNotifier implements PlaybackQueue {
  _FollowedQueue(List<PlaybackItem> items) : _list = PlaybackList(items);

  final PlaybackList _list;
  final List<(PlaybackItem, PlaybackOrder)> followed = [];
  bool isAwaited = false;

  set items(List<PlaybackItem> items) {
    _list.items = items;
    notifyListeners();
  }

  @override
  bool contains(PlaybackItemKey key) => _list.contains(key);

  @override
  PlaybackItem? neighbour(PlaybackItemKey from, PlaybackMove move) =>
      _list.neighbour(from, move);

  @override
  bool awaits(PlaybackItemKey from, PlaybackMove move) =>
      isAwaited && move.step != PlaybackStep.previous;

  @override
  void follow(
    PlaybackItem item, {
    PlaybackOrder order = PlaybackOrder.normal,
    PlaybackRepeat repeat = PlaybackRepeat.off,
  }) => followed.add((item, order));
}

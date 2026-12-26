import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

import 'shared_player_bench.dart';

typedef _Empty = PlaybackSlotState$Empty;
typedef _Loading = PlaybackSlotState$Loading;
typedef _Playing = PlaybackSlotState$Playing;
typedef _Paused = PlaybackSlotState$Paused;
typedef _Failed = PlaybackSlotState$Failed;

/// A queue a test answers for.
final class _HandQueue extends ChangeNotifier implements PlaybackQueue {
  PlaybackItem? next;
  bool isAwaited = false;
  final List<(String, PlaybackOrder, PlaybackRepeat)> followed = [];

  void come(PlaybackItem? item) {
    next = item;
    isAwaited = false;
    notifyListeners();
  }

  @override
  bool contains(PlaybackItemKey key) => true;

  @override
  PlaybackItem? neighbour(PlaybackItemKey from, PlaybackMove move) =>
      from == next?.key ? null : next;

  @override
  bool awaits(PlaybackItemKey from, PlaybackMove move) => isAwaited;

  @override
  void follow(
    PlaybackItem item, {
    PlaybackOrder order = PlaybackOrder.normal,
    PlaybackRepeat repeat = PlaybackRepeat.off,
  }) => followed.add((item.key.id, order, repeat));
}

/// One case per row of the shared player's table, named by it.
void main() {
  final a = SharedPlayerBench.voiceItem('a');
  final b = SharedPlayerBench.voiceItem('b');
  final c = SharedPlayerBench.voiceItem('c');
  final round = SharedPlayerBench.roundItem('round');
  final song = SharedPlayerBench.musicItem('song');
  final whole = SharedPlayerBench.voiceItem('whole', needsWhole: true);
  const half = Duration(milliseconds: 500);
  const faded = SharedPlayerPolicy(
    fades: PlaybackFades(
      kinds: {
        SoundKind.voiceMessage: PlaybackFade(
          start: Duration(milliseconds: 100),
          resume: Duration(milliseconds: 200),
          pause: Duration(milliseconds: 300),
          stop: half,
        ),
      },
      pauseNeeds: Duration(seconds: 1),
      pauseNeedsForeground: true,
    ),
  );

  void row(
    String name,
    void Function(SharedPlayerBench bench) body, {
    SharedPlayerPolicy policy = const SharedPlayerPolicy(),
    SoundRoutePolicy routes = const SoundRoutePolicy(),
    bool hasPictures = true,
  }) => test(
    name,
    () => SharedPlayerBench.run(
      body,
      policy: policy,
      routes: routes,
      hasPictures: hasPictures,
    ),
  );

  group('S-01 play a streamed item', () {
    row('from empty: loading, its claim filed, then playing', (bench) {
      final states = valuesOf(bench.player.voice.state);
      bench.player.play(a);
      expect(bench.voice, holds<_Loading>(a));
      expect(bench.sound.last.claim.kind, SoundKind.voiceMessage);
      bench.settle();
      expect(bench.voice, holds<_Playing>(a));
      expect(bench.engineOf(a).state.value.playing, isTrue);
      expect(states.map((state) => state.item).toSet(), {a});
      expect(bench.sound.last.outputId, bench.engineOf(a).soundOutput);
    });

    row('from a beginning of its own', (bench) {
      bench.player.play(a, startAt: const Duration(seconds: 7));
      bench.settle();
      expect(bench.player.voice.position, const Duration(seconds: 7));
    });

    row('over another: the new one instead, on the claim it had', (bench) {
      final old = bench.start(a);
      final states = valuesOf(bench.player.voice.state);
      bench.start(b);
      expect(bench.voice, holds<_Playing>(b));
      expect(old.isDisposed, isTrue);
      expect(bench.sound.handles, hasLength(1));
      expect(states.whereType<_Empty>(), isEmpty);
    });

    row('over another: the old one fades by the policy', (bench) {
      final old = bench.start(a);
      bench.start(b);
      expect(old.state.value.volume, 0);
      expect(old.volumeOver, half);
      bench.elapse(499);
      expect(old.isDisposed, isFalse);
      bench.elapse(1);
      expect(old.isDisposed, isTrue);
    }, policy: faded);

    row('a round over a voice files the claim of its kind', (bench) {
      bench.start(a);
      bench.start(round);
      expect(bench.voice, holds<_Playing>(round));
      expect(bench.sound.holding.map((handle) => handle.claim.kind), [
        SoundKind.roundMessage,
      ]);
      expect(bench.engineOf(round).use.hasPicture, isTrue);
      expect(bench.engineOf(a).use.hasPicture, isFalse);
    });

    row('music plays in the other slot', (bench) {
      bench.start(a);
      bench.start(song);
      expect(bench.voice, holds<_Playing>(a));
      expect(bench.music, holds<_Playing>(song));
      expect(bench.player.foremost.value, bench.player.voice);
    });

    row('a start fades in once it can sound', (bench) {
      bench.player.play(a);
      expect(bench.engineOf(a).state.value.volume, 0);
      bench.settle();
      expect(bench.engineOf(a).state.value.volume, 1);
      expect(bench.engineOf(a).volumeOver, const Duration(milliseconds: 100));
    }, policy: faded);
  });

  group('S-02 play an item that must be whole', () {
    row('not here: loading without a claim, then playing', (bench) {
      bench.start(song);
      bench.player.play(whole);
      bench.settle();
      expect(bench.voice, holds<_Loading>(whole));
      expect(bench.transfers.downloads.map((it) => it.key), [whole.media]);
      expect(bench.sound.handles, hasLength(1));
      expect(bench.backend.latestFor(whole.media), isNull);
      bench.transfers
        ..setFile(whole.media, '/file')
        ..drive(whole.media, AssetTransfer.none);
      bench.settle();
      expect(bench.voice, holds<_Playing>(whole));
      expect(bench.sound.handles, hasLength(2));
      expect(bench.transfers.leasesHeld, 1);
    });

    row('here: plays at once', (bench) {
      bench.transfers.setFile(whole.media, '/file');
      bench.start(whole);
      expect(bench.voice, holds<_Playing>(whole));
      expect(bench.transfers.downloads, isEmpty);
    });

    row('here without a file, as in a browser: plays at once', (bench) {
      bench.transfers.setBytes(whole.media, Uint8List(1));
      bench.start(whole);
      expect(bench.voice, holds<_Playing>(whole));
    });

    row('a kind of the policy', (bench) {
      bench.player.play(a);
      bench.settle();
      expect(bench.voice, holds<_Loading>(a));
      bench.start(round);
      expect(bench.voice, holds<_Playing>(round));
    }, policy: SharedPlayerPolicy.$Android);

    row('closed while it asks for the file: nothing is left', (bench) {
      bench.transfers.setFile(whole.media, '/file');
      bench.player.play(whole);
      bench.player.voice.close();
      bench.settle();
      expect(bench.voice, isA<_Empty>());
      expect(bench.backend.created, isEmpty);
    });

    row('in a queue the claim is kept, silent, until it is whole', (bench) {
      final first = bench.start(a, queue: PlaybackList([a, whole]));
      first.advance(SharedPlayerBench.length);
      bench.settle();
      expect(bench.voice, holds<_Loading>(whole));
      expect(bench.sound.last.isOver, isFalse);
      expect(bench.sound.last.answers, [SoundAnswer.silent]);
      bench.transfers
        ..setFile(whole.media, '/file')
        ..drive(whole.media, AssetTransfer.none);
      bench.settle();
      expect(bench.voice, holds<_Playing>(whole));
      expect(bench.sound.handles, hasLength(1));
      expect(bench.sound.last.answers.last, SoundAnswer.done);
    });
  });

  group('S-03 play the item it has', () {
    row('playing stays, paused plays on', (bench) {
      final engine = bench.start(a)..advance(const Duration(seconds: 3));
      bench.player.play(a);
      expect(bench.voice, holds<_Playing>(a));
      bench.player.voice.pause();
      bench.player.play(a);
      expect(bench.voice, holds<_Playing>(a));
      expect(bench.player.voice.position, const Duration(seconds: 3));
      expect(bench.backend.created, [engine]);
      expect(bench.sound.last.answers, [SoundAnswer.silent, SoundAnswer.done]);
    });

    row('failed is tried again from where it stood', (bench) {
      bench.start(a)
        ..advance(const Duration(seconds: 3))
        ..fail('broken');
      expect(bench.voice, holds<_Failed>(a));
      bench.start(a);
      expect(bench.voice, holds<_Playing>(a));
      expect(bench.player.voice.position, const Duration(seconds: 3));
    });

    row('playing on fades in', (bench) {
      final engine = bench.start(a);
      bench.player.voice.pause();
      bench.elapse(300);
      bench.player.voice.play();
      expect(engine.state.value.volume, 1);
      expect(engine.volumeOver, const Duration(milliseconds: 200));
    }, policy: faded);
  });

  group('S-04 pause', () {
    row('nothing without an item', (bench) {
      bench.player.voice.pause();
      expect(bench.voice, isA<_Empty>());
    });

    row('the arbiter hears that it is silent', (bench) {
      final engine = bench.start(a);
      bench.player.voice.pause();
      expect(bench.voice, holds<_Paused>(a));
      expect(engine.state.value.playing, isFalse);
      expect(bench.sound.last.answers, [SoundAnswer.silent]);
    });

    row('while it loads: the download goes on, nothing sounds', (bench) {
      bench.player.play(whole);
      bench.settle();
      bench.player.voice.pause();
      expect(bench.voice, holds<_Paused>(whole));
      bench.transfers
        ..setFile(whole.media, '/file')
        ..drive(whole.media, AssetTransfer.none);
      bench.settle();
      expect(bench.voice, holds<_Paused>(whole));
      expect(bench.transfers.cancels, isEmpty);
      expect(bench.sound.handles, isEmpty);
      bench.player.voice.play();
      bench.settle();
      expect(bench.voice, holds<_Playing>(whole));
    });

    row('cancels a return', (bench) {
      bench.start(a);
      bench.sound.last.give(
        const SoundVerdict.pause(after: SoundAfter.comesBackPlaying),
      );
      bench.player.voice.pause();
      expect((bench.voice as _Paused).comesBack, isFalse);
      expect(bench.sound.last.answers.last, SoundAnswer.silent);
    });

    row('fades out, then the engine stops', (bench) {
      final engine = bench.start(a);
      bench.player.voice.pause();
      expect(bench.voice, holds<_Paused>(a));
      expect(engine.state.value.volume, 0);
      expect(engine.volumeOver, const Duration(milliseconds: 300));
      expect(engine.state.value.playing, isTrue);
      bench.elapse(300);
      expect(engine.state.value.playing, isFalse);
    }, policy: faded);

    row('no fade near the end or in the background', (bench) {
      final engine = bench.start(a);
      bench.isInForeground = false;
      bench.player.voice.pause();
      expect(engine.state.value.playing, isFalse);
      bench.isInForeground = true;
      bench.player.voice.play();
      engine.advance(const Duration(milliseconds: 59500));
      bench.player.voice.pause();
      expect(engine.state.value.playing, isFalse);
    }, policy: faded);
  });

  group('S-05 play what nothing here plays', () {
    row('refused, the slot as it was, told each time', (bench) {
      bench.start(a);
      final refusals = bench.refusals;
      expect(bench.player.canPlay(round), isFalse);
      bench.player
        ..play(round)
        ..play(round);
      expect(bench.voice, holds<_Playing>(a));
      expect(refusals, [
        ('round', PlaybackProblem.unplayable),
        ('round', PlaybackProblem.unplayable),
      ]);
      bench.start(b);
      expect(bench.player.refusal.value, isNull);
    }, hasPictures: false);
  });

  group('S-06 the arbiter refuses the start', () {
    for (final (reason, problem) in [
      (SoundRefusal.callInProgress, PlaybackProblem.callInProgress),
      (SoundRefusal.microphoneTaken, PlaybackProblem.microphoneTaken),
      (SoundRefusal.activationFailed, PlaybackProblem.activationFailed),
    ]) {
      row('at once, ${reason.name}: the slot as it was', (bench) {
        bench.start(a);
        final refusals = bench.refusals;
        bench.sound.refuseNext = reason;
        bench.player.play(round);
        bench.settle();
        expect(bench.voice, holds<_Playing>(a));
        expect(bench.sound.holding, hasLength(1));
        expect(refusals, [('round', problem)]);
      });
    }

    row('later: the item leaves', (bench) {
      final refusals = bench.refusals;
      bench.player.play(a);
      bench.sound.last.give(
        const SoundVerdict.refused(SoundRefusal.activationFailed),
      );
      expect(bench.voice, isA<_Empty>());
      expect(refusals, [('a', PlaybackProblem.activationFailed)]);
    });

    row('once its file is here: the item leaves', (bench) {
      final refusals = bench.refusals;
      bench.transfers.setFile(whole.media, '/file');
      bench.sound.refuseNext = SoundRefusal.microphoneTaken;
      bench.player.play(whole);
      bench.settle();
      expect(bench.voice, isA<_Empty>());
      expect(refusals, [('whole', PlaybackProblem.microphoneTaken)]);
    });
  });

  group('S-07 the platform refuses to sound', () {
    row('at the start: the item leaves', (bench) {
      final refusals = bench.refusals;
      bench.backend.refusesNextPlay = true;
      bench.player.play(a);
      bench.settle();
      expect(bench.voice, isA<_Empty>());
      expect(refusals, [('a', PlaybackProblem.activationFailed)]);
      expect(bench.sound.holding, isEmpty);
      bench.start(a);
      expect(bench.voice, holds<_Playing>(a));
    });

    row('once it sounded: paused where it is', (bench) {
      final refusals = bench.refusals;
      bench.start(a).advance(const Duration(seconds: 3));
      bench.player.voice.pause();
      bench.backend.refusesNextPlay = true;
      bench.player.voice.play();
      bench.settle();
      expect(bench.voice, holds<_Paused>(a));
      expect(bench.player.voice.position, const Duration(seconds: 3));
      expect(refusals, [('a', PlaybackProblem.activationFailed)]);
      bench.player.voice.play();
      bench.settle();
      expect(bench.voice, holds<_Playing>(a));
    });

    row('once it sounded and was moved back to 0: paused', (bench) {
      bench.start(a).advance(const Duration(seconds: 3));
      bench.player.voice
        ..pause()
        ..seekTo(Duration.zero);
      bench.backend.refusesNextPlay = true;
      bench.player.voice.play();
      bench.settle();
      expect(bench.voice, holds<_Paused>(a));
    });
  });

  group('S-08 the download fails', () {
    row('failed, missing; playing it is a new try', (bench) {
      bench.player.play(whole);
      bench.settle();
      bench.transfers.drive(
        whole.media,
        const AssetTransfer.failed(AssetFailureKind.permanent),
      );
      expect((bench.voice as _Failed).problem, PlaybackProblem.missing);
      bench.player.voice.play();
      bench.settle();
      expect(bench.voice, holds<_Loading>(whole));
      expect(bench.transfers.downloads, hasLength(2));
    });

    row('nothing here downloads: failed, missing, at once', (bench) {
      bench.transfers.canDownload = false;
      bench.player.play(whole);
      bench.settle();
      expect((bench.voice as _Failed).problem, PlaybackProblem.missing);
      bench.player.voice.play();
      bench.settle();
      expect((bench.voice as _Failed).problem, PlaybackProblem.missing);
      expect(bench.transfers.downloads, hasLength(2));
    });
  });

  group('S-09 the download is cancelled', () {
    row('while it waits for it: the item leaves', (bench) {
      bench.player.play(whole);
      bench.settle();
      bench.transfers.cancel(whole.media);
      expect(bench.voice, isA<_Empty>());
    });

    row('while it streams: plays on', (bench) {
      bench.start(song);
      bench.transfers
        ..download(song.media)
        ..cancel(song.media);
      expect(bench.music, holds<_Playing>(song));
    });

    row(
      'while it streams, by the policy: the item leaves',
      (bench) {
        bench.start(song);
        bench.transfers
          ..download(song.media)
          ..cancel(song.media);
        expect(bench.music, isA<_Empty>());
      },
      policy: SharedPlayerPolicy.$Android,
    );
  });

  group('S-10 the engine fails', () {
    row('failed, unplayable, with why, and the claim is given up', (bench) {
      final engine = bench.start(a)..fail('broken');
      bench.settle();
      final state = bench.voice as _Failed;
      expect(state.item, a);
      expect(state.problem, PlaybackProblem.unplayable);
      expect(state.error, 'broken');
      expect(engine.isDisposed, isTrue);
      expect(bench.sound.holding, isEmpty);
    });
  });

  group('S-11 seek', () {
    const there = Duration(seconds: 20);
    row('nothing without an item', (bench) {
      bench.player.voice.seekTo(there);
      expect(bench.player.voice.position, Duration.zero);
    });

    row('playing and paused move, and tell', (bench) {
      bench.start(a);
      bench.player.voice.seekTo(there);
      expect(bench.player.voice.position, there);
      expect((bench.voice as PlaybackSlotState$Holding).position, there);
      bench.player.voice
        ..pause()
        ..seekTo(there * 2);
      expect(bench.voice, holds<_Paused>(a));
      expect((bench.voice as PlaybackSlotState$Holding).position, there * 2);
    });

    row('loading and failed start there', (bench) {
      bench.player.play(whole);
      bench.settle();
      bench.player.voice.seekTo(there);
      bench.transfers.drive(
        whole.media,
        const AssetTransfer.failed(AssetFailureKind.permanent),
      );
      bench.transfers.setFile(whole.media, '/file');
      bench.player.voice.play();
      bench.settle();
      expect(bench.voice, holds<_Playing>(whole));
      expect(bench.player.voice.position, there);
      bench.engineOf(whole).fail('broken');
      bench.player.voice
        ..seekTo(there * 2)
        ..play();
      bench.settle();
      expect(bench.player.voice.position, there * 2);
    });
  });

  group('S-12 hold of the position', () {
    row('silent until let go, the state stays', (bench) {
      final engine = bench.start(a);
      bench.player.voice.holdPosition(pauses: true);
      expect(engine.state.value.playing, isFalse);
      expect(bench.voice, holds<_Playing>(a));
      bench.player.voice.releasePosition();
      expect(engine.state.value.playing, isTrue);
    });

    row('without a pause it plays on', (bench) {
      final engine = bench.start(a);
      bench.player.voice.holdPosition();
      expect(engine.state.value.playing, isTrue);
      bench.player.voice.releasePosition();
      expect(bench.voice, holds<_Playing>(a));
    });

    row('let go plays a paused one when asked to', (bench) {
      bench.start(a);
      bench.player.voice
        ..pause()
        ..holdPosition(pauses: true)
        ..releasePosition();
      expect(bench.voice, holds<_Paused>(a));
      bench.player.voice
        ..holdPosition(pauses: true)
        ..releasePosition(plays: true);
      expect(bench.voice, holds<_Playing>(a));
    });
  });

  row('S-13 speed: applied, and kept for the next', (bench) {
    bench.player.voice.setSpeed(1.5);
    expect(bench.voice.speed, 1.5);
    final engine = bench.start(a);
    expect(engine.state.value.speed, 1.5);
    bench.player.voice.setSpeed(2);
    expect(engine.state.value.speed, 2);
    expect(bench.voice.speed, 2);
    expect(bench.start(b).state.value.speed, 2);
    expect(bench.music.speed, 1);
  });

  row('S-14 scan: the rate alone, the speed told stays', (bench) {
    final engine = bench.start(a);
    bench.player.voice
      ..setSpeed(1.5)
      ..scan(4);
    expect(engine.state.value.speed, 4);
    expect(bench.voice.speed, 1.5);
    bench.player.voice.scan(null);
    expect(engine.state.value.speed, 1.5);
    bench.player.voice
      ..scan(4)
      ..pause();
    expect(engine.state.value.speed, 1.5);
    bench.player.voice.scan(4);
    expect(engine.state.value.speed, 1.5);
  });

  group('S-15 the item ends, there is a next', () {
    row('of its kind: on the same claim, never empty between', (bench) {
      final states = valuesOf(bench.player.voice.state);
      bench
          .start(a, queue: PlaybackList([a, b]))
          .advance(SharedPlayerBench.length);
      bench.settle();
      expect(bench.voice, holds<_Playing>(b));
      expect(bench.sound.handles, hasLength(1));
      expect(bench.sound.last.answers, isEmpty);
      expect(bench.sound.last.outputId, bench.engineOf(b).soundOutput);
      expect(states.whereType<_Empty>(), isEmpty);
    });

    row('of another kind: its own claim, filed before the old ends', (bench) {
      final holders = <int>[];
      bench.sound.addHoldersListener(
        () => holders.add(bench.sound.holding.length),
      );
      bench
          .start(a, queue: PlaybackList([a, round]))
          .advance(SharedPlayerBench.length);
      bench.settle();
      expect(bench.voice, holds<_Playing>(round));
      expect(holders, [1, 2, 1]);
    });

    row('one nothing here plays is passed over', (bench) {
      bench
          .start(a, queue: PlaybackList([a, round, b]))
          .advance(SharedPlayerBench.length);
      bench.settle();
      expect(bench.voice, holds<_Playing>(b));
    }, hasPictures: false);

    row('a refused one leaves', (bench) {
      final engine = bench.start(a, queue: PlaybackList([a, round]));
      bench.sound.refuseNext = SoundRefusal.callInProgress;
      engine.advance(SharedPlayerBench.length);
      bench.settle();
      expect(bench.voice, isA<_Empty>());
      expect(bench.sound.holding, isEmpty);
    });
  });

  group('S-16 the queue ends', () {
    row('the item leaves', (bench) {
      bench.start(a).advance(SharedPlayerBench.length);
      expect(bench.voice, isA<_Empty>());
      expect(bench.sound.holding, isEmpty);
    });

    row(
      'or stays, paused at 0, without a claim',
      (bench) {
        bench.start(song).advance(SharedPlayerBench.length);
        bench.settle();
        expect(bench.music, holds<_Paused>(song));
        expect(bench.player.music.position, Duration.zero);
        expect(bench.sound.holding, isEmpty);
        expect(bench.backend.live, isEmpty);
        bench.player.music.play();
        bench.settle();
        expect(bench.music, holds<_Playing>(song));
        expect(bench.sound.holding, hasLength(1));
      },
      policy: SharedPlayerPolicy.$Android,
    );
  });

  group('S-17 the item ends and repeats', () {
    row('from 0 on the same engine', (bench) {
      bench.player.voice.setRepeat(PlaybackRepeat.one);
      final engine = bench.start(a)..advance(SharedPlayerBench.length);
      bench.settle();
      expect(bench.voice, holds<_Playing>(a));
      expect(bench.voice.repeat, PlaybackRepeat.one);
      expect(bench.player.voice.position, Duration.zero);
      expect(bench.backend.created, [engine]);
      expect(engine.state.value.playing, isTrue);
    });

    row('the whole queue from its first', (bench) {
      bench.player.voice.setRepeat(PlaybackRepeat.all);
      bench
          .start(b, queue: PlaybackList([a, b]))
          .advance(SharedPlayerBench.length);
      bench.settle();
      expect(bench.voice, holds<_Playing>(a));
    });
  });

  row('S-18 next and previous: the neighbour, and nothing at the ends', (
    bench,
  ) {
    bench.player.voice.next();
    bench.start(b, queue: PlaybackList([a, b, c]));
    final state = bench.voice as PlaybackSlotState$Holding;
    expect((state.hasPrevious, state.hasNext), (true, true));
    bench.player.voice
      ..pause()
      ..next();
    bench.settle();
    expect(bench.voice, holds<_Playing>(c));
    expect((bench.voice as PlaybackSlotState$Holding).hasNext, isFalse);
    bench.player.voice.next();
    expect(bench.voice, holds<_Playing>(c));
    bench.player.voice.previous();
    expect(bench.voice.item, b);
    bench.player.voice.previous();
    expect(bench.voice.item, a);
    bench.player.voice.previous();
    expect(bench.voice.item, a);
  });

  row('S-19 the item is deleted: it leaves', (bench) {
    final queue = PlaybackList([a, b]);
    final engine = bench.start(a, queue: queue);
    queue.items = [b];
    bench.settle();
    expect(bench.voice, isA<_Empty>());
    expect(engine.isDisposed, isTrue);
    expect(bench.sound.holding, isEmpty);
  });

  row('S-20 another item is deleted: it plays on', (bench) {
    final queue = PlaybackList([a, b]);
    bench.start(a, queue: queue);
    queue.items = [a];
    expect(bench.voice, holds<_Playing>(a));
    expect((bench.voice as PlaybackSlotState$Holding).hasNext, isFalse);
  });

  group('S-21 close', () {
    row('the item leaves, the claim is given up, the queue dropped', (bench) {
      final queue = PlaybackList([a, b]);
      final engine = bench.start(a, queue: queue);
      bench.player.voice.close();
      expect(bench.voice, isA<_Empty>());
      expect(bench.sound.holding, isEmpty);
      expect(engine.volumeOver, half);
      queue.items = [b];
      bench.player.voice.next();
      expect(bench.voice, isA<_Empty>());
    }, policy: faded);

    row('the download goes on', (bench) {
      bench.player.play(whole);
      bench.settle();
      bench.player.voice.close();
      expect(bench.voice, isA<_Empty>());
      expect(bench.transfers.cancels, isEmpty);
      expect(bench.transfers.isWatched(whole.media), isFalse);
    });

    row('the other slot is not touched', (bench) {
      bench.start(a);
      bench.start(song);
      bench.player.voice.close();
      expect(bench.music, holds<_Playing>(song));
      expect(bench.player.foremost.value, bench.player.music);
      bench.player.music.close();
      expect(bench.player.foremost.value, isNull);
    });
  });

  group('S-22 the owner is left', () {
    final elsewhere = SharedPlayerBench.musicItem('else', owner: 'other');
    for (final (leaving, matcher) in [
      (PlaybackLeaving.goesOn, holds<_Playing>(a)),
      (PlaybackLeaving.pauses, holds<_Paused>(a)),
      (PlaybackLeaving.stops, isA<_Empty>()),
    ]) {
      row(
        leaving.name,
        (bench) {
          bench.start(a);
          bench.start(elsewhere);
          bench.player.leaveOwner('chat');
          expect(bench.voice, matcher);
          expect(bench.music, holds<_Playing>(elsewhere));
        },
        policy: SharedPlayerPolicy(
          whenOwnerLeaves: {
            SoundKind.voiceMessage: leaving,
            SoundKind.music: leaving,
          },
        ),
      );
    }
  });

  row(
    'S-23 the app is locked: a kind of the policy leaves',
    (bench) {
      bench.transfers.setFile(a.media, '/file');
      bench.start(a);
      bench.player.lock();
      expect(bench.voice, holds<_Playing>(a));
      bench.start(round);
      bench.player.lock();
      expect(bench.voice, isA<_Empty>());
    },
    policy: SharedPlayerPolicy.$Android,
  );

  group('S-24 verdict: pause, comes back playing', () {
    const verdict = SoundVerdict.pause(after: SoundAfter.comesBackPlaying);
    row('playing: paused at once, without a fade', (bench) {
      final engine = bench.start(a);
      bench.sound.last.give(verdict);
      expect((bench.voice as _Paused).comesBack, isTrue);
      expect(engine.state.value.playing, isFalse);
      expect(bench.sound.last.answers, [SoundAnswer.done]);
    }, policy: faded);

    row('loading: the same', (bench) {
      bench.player.play(a);
      bench.sound.last.give(verdict);
      expect((bench.voice as _Paused).comesBack, isTrue);
      bench.settle();
      expect(bench.engineOf(a).state.value.playing, isFalse);
    });

    row('paused: stays, and does not come back', (bench) {
      bench.start(a);
      bench.player.voice.pause();
      bench.sound.last.give(verdict);
      expect((bench.voice as _Paused).comesBack, isFalse);
      expect(bench.sound.last.answers.last, SoundAnswer.silent);
      bench.sound.last.give(const SoundVerdict.goOn());
      expect(bench.voice, holds<_Paused>(a));
    });

    row('a fade out under way ends', (bench) {
      final engine = bench.start(a);
      bench.player.voice.pause();
      bench.sound.last.give(verdict);
      expect(engine.state.value.playing, isFalse);
    }, policy: faded);
  });

  for (final (name, after) in [
    ('S-25 verdict: pause, comes back paused', SoundAfter.comesBackPaused),
    ('S-26 verdict: pause, nothing', SoundAfter.nothing),
  ]) {
    row('$name: paused', (bench) {
      final engine = bench.start(a);
      bench.sound.last.give(SoundVerdict.pause(after: after));
      expect((bench.voice as _Paused).comesBack, isFalse);
      expect(engine.state.value.playing, isFalse);
      expect(bench.sound.last.answers, [SoundAnswer.done]);
    });

    row('S-27 play after ${name.substring(0, 4)}: a new claim', (bench) {
      bench.start(a);
      final old = bench.sound.last..give(SoundVerdict.pause(after: after));
      bench.player.voice.play();
      expect(bench.sound.last, isNot(old));
      expect(old.isOver, isTrue);
      expect(bench.voice, holds<_Playing>(a));
      expect(bench.sound.last.outputId, bench.engineOf(a).soundOutput);
    });
  }

  row('S-27 the new claim is refused: it stays paused', (bench) {
    bench.start(a);
    final refusals = bench.refusals;
    bench.sound.last.give(const SoundVerdict.pause());
    bench.sound.refuseNext = SoundRefusal.callInProgress;
    bench.player.voice.play();
    expect(bench.voice, holds<_Paused>(a));
    expect(refusals, [('a', PlaybackProblem.callInProgress)]);
  });

  group('S-28 verdict: go on, playing', () {
    row('comes back playing, over its fade', (bench) {
      final engine = bench.start(a);
      bench.sound.last
        ..give(const SoundVerdict.pause(after: SoundAfter.comesBackPlaying))
        ..give(const SoundVerdict.goOn(fade: half));
      expect(bench.voice, holds<_Playing>(a));
      expect(engine.state.value.playing, isTrue);
      expect(engine.volumeOver, half);
    });

    row('told again, as after a pause of the platform: sounds on', (bench) {
      final engine = bench.start(a)..pauseAhead();
      bench.sound.last.give(const SoundVerdict.goOn(fade: half));
      expect(engine.isPausedAhead, isFalse);
      expect(bench.voice, holds<_Playing>(a));
    });
  });

  row('S-29 verdict: go on, not playing: the claim stands', (bench) {
    bench.start(a);
    bench.sound.last
      ..give(const SoundVerdict.pause(after: SoundAfter.comesBackPaused))
      ..give(const SoundVerdict.goOn(playing: false));
    expect(bench.voice, holds<_Paused>(a));
    bench.player.voice.play();
    expect(bench.voice, holds<_Playing>(a));
    expect(bench.sound.handles, hasLength(1));
    expect(bench.sound.last.answers.last, SoundAnswer.done);
  });

  group('S-30 verdict: go on at a level', () {
    row('playing: the level of its volume, over the fade', (bench) {
      final engine = bench.start(song);
      bench.player.setVolume(0.5);
      bench.sound.last.give(const SoundVerdict.goOnAtLevel(0.2, fade: half));
      expect(engine.state.value.volume, closeTo(0.1, 1e-9));
      expect(engine.volumeOver, half);
      expect(bench.music, holds<_Playing>(song));
      bench.sound.last.give(const SoundVerdict.goOn(fade: half));
      expect(engine.state.value.volume, 0.5);
    });

    row('paused: the level once it plays', (bench) {
      final engine = bench.start(song);
      bench.player.music.pause();
      bench.sound.last.give(const SoundVerdict.goOnAtLevel(0.2));
      expect(bench.music, holds<_Paused>(song));
      expect(engine.state.value.playing, isFalse);
      bench.player.music.play();
      expect(engine.state.value.volume, closeTo(0.2, 1e-9));
    });
  });

  row('S-31 verdict: stop: leaves, fading by the verdict', (bench) {
    final engine = bench.start(song);
    bench.sound.last.give(const SoundVerdict.stop(fade: half));
    expect(bench.music, isA<_Empty>());
    expect(bench.sound.last.isOver, isTrue);
    expect(bench.sound.last.answers, [SoundAnswer.done]);
    expect(engine.state.value.volume, 0);
    expect(engine.volumeOver, half);
    bench.elapse(500);
    expect(engine.isDisposed, isTrue);
  });

  row('S-32 verdict: wait: loading, silent, until it goes on', (bench) {
    final engine = bench.start(a);
    bench.sound.last.give(const SoundVerdict.wait());
    expect(bench.voice, holds<_Loading>(a));
    expect(engine.state.value.playing, isFalse);
    bench.sound.last.give(const SoundVerdict.goOn());
    expect(bench.voice, holds<_Playing>(a));
    expect(engine.state.value.playing, isTrue);
  });

  row(
    'S-33 at the ear: from 0 with little played',
    (bench) {
      final engine = bench.start(a)..advance(const Duration(milliseconds: 900));
      bench.sound.last.moveTo(const SoundOutput.earpiece());
      expect(bench.player.voice.position, Duration.zero);
      expect(bench.voice, holds<_Playing>(a));
      bench.sound.last.moveTo(const SoundOutput.system());
      engine.advance(const Duration(milliseconds: 1000));
      bench.sound.last.moveTo(const SoundOutput.earpiece());
      expect(bench.player.voice.position, const Duration(seconds: 1));
    },
    routes: SoundPolicies.android.routes,
  );

  row('S-34 the output changes: the engine is sent there', (bench) {
    final engine = bench.start(a);
    bench.sound.last.moveTo(const SoundOutput.device('desk'));
    expect(engine.output, const SoundOutput.device('desk'));
    bench.start(b);
    expect(bench.engineOf(b).output, const SoundOutput.device('desk'));
  });

  group('S-35 volume and mute', () {
    row(
      'the gain of the policy, muted and back',
      (bench) {
        expect(bench.player.volume.value, const PlaybackVolume(0.9));
        final engine = bench.start(a);
        expect(engine.state.value.volume, closeTo(0.729, 1e-9));
        bench.player.setVolume(0.5);
        expect(engine.state.value.volume, closeTo(0.125, 1e-9));
        bench.player.setMuted(muted: true);
        expect(engine.state.value.volume, 0);
        expect(
          bench.player.volume.value,
          const PlaybackVolume(0.5, isMuted: true),
        );
        bench.player.setMuted(muted: false);
        expect(engine.state.value.volume, closeTo(0.125, 1e-9));
        bench.player
          ..setMuted(muted: true)
          ..setVolume(1);
        expect(bench.player.volume.value, const PlaybackVolume(1));
      },
      policy: SharedPlayerPolicy.$Desktop,
    );

    row('no louder than the policy says', (bench) {
      bench.player.setVolume(3);
      expect(bench.player.volume.value, const PlaybackVolume(2));
      expect(bench.start(song).state.value.volume, 1);
      expect(bench.start(round).state.value.volume, 2);
    }, policy: SharedPlayerPolicy.$Web);
  });

  group('While a start is under way', () {
    row('a new queue is there from its first state', (bench) {
      bench.start(a);
      final states = valuesOf(bench.player.voice.state);
      bench.start(b, queue: PlaybackList([a, b]));
      expect(
        states.cast<PlaybackSlotState$Holding>().map((it) => it.hasPrevious),
        everyElement(isTrue),
      );
    });

    row('the slot never tells of the item it leaves', (bench) {
      bench.sound.pausesOthers = true;
      bench.start(a);
      final states = valuesOf(bench.player.voice.state);
      bench.start(round);
      expect(states.map((state) => state.item).toSet(), {round});
    });

    row('a refused start keeps the queue', (bench) {
      bench.start(a, queue: PlaybackList([a, b]));
      bench.sound.refuseNext = SoundRefusal.callInProgress;
      bench.player.play(round, queue: PlaybackList([round]));
      bench.player.voice.next();
      expect(bench.voice.item, b);
    });
  });

  group('A view', () {
    row('watches its item, and hears of no other', (bench) {
      final ofA = bench.player.watch(a.key);
      final ofB = bench.player.watch(b.key);
      final toldA = valuesOf(ofA);
      final toldB = valuesOf(ofB);
      bench.start(a);
      expect(ofA.value, bench.voice);
      expect(toldB, isEmpty);
      bench.start(b);
      expect(ofA.value, isA<_Empty>());
      expect(toldA.last, isA<_Empty>());
      final count = toldA.length;
      bench.player.voice.pause();
      expect(toldA, hasLength(count));
      expect(toldB.last, holds<_Paused>(b));
    });

    row('gets the picture of a round, and of nothing else', (bench) {
      bench.start(a);
      expect(bench.player.voice.picture.value, isNull);
      bench.start(round);
      expect(bench.player.voice.picture.value?.textureId, isNotNull);
      bench.player.voice.close();
      expect(bench.player.voice.picture.value, isNull);
    });
  });

  row('a stall shows as loading and its end as playing', (bench) {
    final engine = bench.start(a)..stall();
    expect(bench.voice, holds<_Loading>(a));
    engine.resume();
    expect(bench.voice, holds<_Playing>(a));
  });

  row('a command after dispose does nothing', (bench) {
    bench.player.dispose();
    bench.player.play(a);
    bench.settle();
    expect(bench.backend.created, isEmpty);
  });

  row('after dispose nothing it told of can be listened to', (bench) {
    final player = bench.player..dispose();
    for (final told in <Listenable>[
      player.foremost,
      player.refusal,
      player.volume,
      for (final slot in [player.voice, player.music]) ...[
        slot.state,
        slot.picture,
        slot.queue,
      ],
    ]) {
      expect(() => told.addListener(() {}), throwsFlutterError);
    }
  });

  group('S-36 the next item is still to come', () {
    row('at the end: loading, silent, on the claim it has; then it', (bench) {
      final queue = _HandQueue()..isAwaited = true;
      bench.start(a, queue: queue).advance(SharedPlayerBench.length);
      bench.settle();
      expect(bench.voice, holds<_Loading>(a));
      expect((bench.voice as PlaybackSlotState$Holding).hasNext, isTrue);
      expect(bench.sound.last.answers, [SoundAnswer.silent]);
      queue.come(b);
      bench.settle();
      expect(bench.voice, holds<_Playing>(b));
      expect(bench.sound.handles, hasLength(1));
      expect(bench.sound.last.answers.last, SoundAnswer.done);
    });

    row('at the end, and none comes: as S-16', (bench) {
      final queue = _HandQueue()..isAwaited = true;
      bench.start(a, queue: queue).advance(SharedPlayerBench.length);
      queue.come(null);
      expect(bench.voice, isA<_Empty>());
    });

    row('asked for: plays on until it is here', (bench) {
      final queue = _HandQueue()..isAwaited = true;
      bench.start(a, queue: queue);
      bench.player.voice.next();
      expect(bench.voice, holds<_Playing>(a));
      queue.come(b);
      bench.settle();
      expect(bench.voice, holds<_Playing>(b));
    });

    row('a pause, a seek, another item: no longer waited for', (bench) {
      final queue = _HandQueue()..isAwaited = true;
      bench.start(a, queue: queue);
      final slot = bench.player.voice;
      for (final command in [
        slot.pause,
        () => slot.seekTo(const Duration(seconds: 1)),
        () => bench.start(c, queue: queue),
      ]) {
        queue
          ..next = null
          ..isAwaited = true;
        slot.next();
        command();
        queue.come(b);
        bench.settle();
        expect(bench.voice.item, isNot(b));
      }
    });

    row('a seek back from the end sounds again', (bench) {
      final queue = _HandQueue()..isAwaited = true;
      bench.start(a, queue: queue).advance(SharedPlayerBench.length);
      bench.player.voice.seekTo(const Duration(seconds: 1));
      bench.settle();
      expect(bench.voice, holds<_Playing>(a));
      expect(bench.sound.last.answers.last, SoundAnswer.done);
    });
  });

  row('S-36 a verdict to go on does not start the ended item over', (bench) {
    final queue = _HandQueue()..isAwaited = true;
    bench.start(a, queue: queue).advance(SharedPlayerBench.length);
    bench.sound.last.give(const SoundVerdict.goOnAtLevel(0.5));
    bench.settle();
    expect(bench.player.voice.position, SharedPlayerBench.length);
  });

  group('S-37 the order', () {
    row('is the slot\'s, for this queue and the next', (bench) {
      final first = _HandQueue();
      final second = _HandQueue();
      bench.player.voice.setOrder(PlaybackOrder.reversed);
      expect(bench.voice.order, PlaybackOrder.reversed);
      bench.start(a, queue: first);
      expect(bench.voice.order, PlaybackOrder.reversed);
      bench.player.voice
        ..setOrder(PlaybackOrder.shuffled)
        ..setRepeat(PlaybackRepeat.all);
      expect(first.followed, [
        ('a', PlaybackOrder.reversed, PlaybackRepeat.off),
        ('a', PlaybackOrder.shuffled, PlaybackRepeat.off),
        ('a', PlaybackOrder.shuffled, PlaybackRepeat.all),
      ]);
      bench.start(b, queue: second);
      expect(second.followed.single.$2, PlaybackOrder.shuffled);
      expect(bench.music.order, PlaybackOrder.normal);
    });

    row('the queue is asked in it, and told of each item', (bench) {
      final queue = PlaybackSourceQueue(
        FakePlaybackQueueSource([a, b, c]),
        policy: PlaybackQueuePolicy.$Desktop,
      );
      bench.start(b, queue: queue);
      bench.player.voice.setOrder(PlaybackOrder.reversed);
      bench.settle();
      bench.player.voice.next();
      bench.settle();
      expect(bench.voice, holds<_Playing>(a));
      final state = bench.voice as PlaybackSlotState$Holding;
      expect((state.hasNext, state.hasPrevious), (false, true));
    });
  });

  row('S-38 the queue a view may show', (bench) {
    final slot = bench.player.voice;
    expect(slot.queue.value, isNull);
    final queue = PlaybackList([a, b]);
    final told = valuesOf(slot.queue);
    bench.start(a, queue: queue);
    expect(slot.queue.value, queue);
    slot
      ..next()
      ..close();
    expect(slot.queue.value, isNull);
    expect(told, [queue, null]);
  });

  group('S-39 the next item is fetched ahead', () {
    SharedPlayerPolicy fetching(PlaybackFetchAhead when) =>
        SharedPlayerPolicy(fetchesNext: {SoundKind.voiceMessage: when});
    List<Object> fetched(SharedPlayerBench bench) => [
      for (final download in bench.transfers.downloads)
        (download.key, download.origin),
    ];
    final ofB = (b.media, TransferOrigin.auto);

    row('never', (bench) {
      bench.start(a, queue: PlaybackList([a, b]));
      expect(fetched(bench), isEmpty);
    }, policy: fetching(PlaybackFetchAhead.never));

    row(
      'at once, by itself and only once',
      (bench) {
        bench.start(a, queue: PlaybackList([a, b, c]));
        expect(fetched(bench), [ofB]);
        bench.player.voice
          ..pause()
          ..play();
        bench.settle();
        expect(fetched(bench), [ofB]);
        bench.player.voice.next();
        bench.settle();
        expect(fetched(bench), [ofB, (c.media, TransferOrigin.auto)]);
      },
      policy: fetching(PlaybackFetchAhead.atOnce),
    );

    row(
      'not when it is here, is the item itself, or was cancelled',
      (bench) {
        bench.transfers.setFile(b.media, '/b');
        bench.start(a, queue: PlaybackList([a, b, c]));
        expect(fetched(bench), isEmpty);
        bench.transfers.drive(c.media, const AssetTransfer.awaitingUser(9));
        bench.player.voice.next();
        bench.settle();
        expect(fetched(bench), isEmpty);
        bench.player.voice.setRepeat(PlaybackRepeat.one);
        bench.player.voice.next();
        bench.settle();
        expect(bench.voice, holds<_Playing>(c));
        expect(fetched(bench), isEmpty);
      },
      policy: fetching(PlaybackFetchAhead.atOnce),
    );

    row('not when the host says no', (bench) {
      bench
        ..mayFetchAhead = false
        ..start(a, queue: PlaybackList([a, b]));
      expect(fetched(bench), isEmpty);
    }, policy: fetching(PlaybackFetchAhead.atOnce));

    row('once its own is here whole', (bench) {
      final engine = bench.start(a, queue: PlaybackList([a, b]));
      expect(fetched(bench), isEmpty);
      bench.transfers.setFile(a.media, '/a');
      engine
        ..stall()
        ..resume();
      bench.settle();
      expect(fetched(bench), [ofB]);
    }, policy: fetching(PlaybackFetchAhead.onceWhole));
  });

  group('S-39 what is asked for ahead is of now', () {
    const ahead = SharedPlayerPolicy(
      fetchesNext: {SoundKind.voiceMessage: PlaybackFetchAhead.onceWhole},
    );
    List<MediaKey> fetched(SharedPlayerBench bench) => [
      for (final download in bench.transfers.downloads) download.key,
    ];

    row('the queue changed meanwhile: the new next one', (bench) {
      final queue = _HandQueue()..next = b;
      bench.transfers
        ..setFile(a.media, '/a')
        ..hold();
      bench.start(a, queue: queue);
      queue.come(c);
      bench.settle();
      bench.transfers.letGo();
      bench.settle();
      expect(fetched(bench), [c.media]);
    }, policy: ahead);

    row('another plays meanwhile: what follows that', (bench) {
      bench.transfers
        ..setFile(a.media, '/a')
        ..setFile(c.media, '/c')
        ..hold();
      bench.start(a, queue: PlaybackList([a, b]));
      bench.start(c, queue: PlaybackList([c, whole]));
      bench.transfers.letGo();
      bench.settle();
      expect(fetched(bench), [whole.media]);
    }, policy: ahead);

    row('a keeper that fails is reported once and stops nothing', (bench) {
      final events = RecordingDiagnostics.install();
      bench.transfers.leaseError = StateError('no store');
      bench.start(a, queue: PlaybackList([a, b]));
      expect(bench.voice, holds<_Playing>(a));
      bench.player.voice
        ..pause()
        ..play();
      bench.settle();
      expect(events.events, [
        isMpxEvent(
          level: MpxEventLevel.warning,
          op: PlayerOp.fileNotAsked,
          fields: {'ahead': true},
          error: isStateError,
        ),
      ]);
    }, policy: ahead);
  });

  row('one whose keeper fails: failed, and tried again by a play', (bench) {
    final events = RecordingDiagnostics.install();
    bench.transfers.leaseError = StateError('no store');
    bench.player.play(whole);
    bench.settle();
    expect(
      bench.voice,
      isA<_Failed>()
          .having((state) => state.problem, 'problem', PlaybackProblem.missing)
          .having((state) => state.error, 'error', isStateError),
    );
    expect(events.events, [
      isMpxEvent(
        level: MpxEventLevel.error,
        op: PlayerOp.fileNotAsked,
        fields: {'ahead': false},
        error: isStateError,
      ),
    ]);
    bench.transfers
      ..leaseError = null
      ..setFile(whole.media, '/whole');
    bench.player.voice.play();
    bench.settle();
    expect(bench.voice, holds<_Playing>(whole));
  });

  group('the system moves the player by itself, for a key of its own', () {
    row('a pause: the slot is paused, its claim silent', (bench) {
      final engine = bench.start(a);
      final states = valuesOf(bench.player.voice.state);
      engine.pause();
      expect(states, [holds<_Paused>(a)]);
      expect(bench.sound.last.answers, [SoundAnswer.silent]);
      bench.player.voice.play();
      expect(engine.state.value.playing, isTrue);
      expect(bench.voice, holds<_Playing>(a));
    });

    row('a play: on a verdict, as its user\'s', (bench) {
      final engine = bench.start(a);
      bench.player.voice.pause();
      engine.play();
      expect(bench.voice, holds<_Playing>(a));
      expect(engine.state.value.playing, isTrue);
      expect(bench.sound.last.answers, [SoundAnswer.silent, SoundAnswer.done]);
    });

    row('a play that is refused the sound: it stands', (bench) {
      final engine = bench.start(a);
      bench.sound.last.give(const SoundVerdict.pause());
      final refusals = bench.refusals;
      bench.sound.refuseNext = SoundRefusal.callInProgress;
      engine.play();
      expect(engine.state.value.playing, isFalse);
      expect(bench.voice, holds<_Paused>(a));
      expect(refusals, [('a', PlaybackProblem.callInProgress)]);
    });

    row('what the player did itself is none of it', (bench) {
      final engine = bench.start(a);
      bench.player.voice.holdPosition(pauses: true);
      expect(engine.state.value.playing, isFalse);
      expect(bench.voice.isOn, isTrue);
      bench.player.voice.releasePosition();
      expect(engine.state.value.playing, isTrue);
      bench.sound.last.give(const SoundVerdict.wait());
      expect(engine.state.value.playing, isFalse);
      expect(bench.voice, holds<_Loading>(a));
      bench.sound.last.give(const SoundVerdict.goOn());
      expect(bench.voice, holds<_Playing>(a));
    });
  });
}

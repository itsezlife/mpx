import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

void main() {
  PlaybackItem item(String id, SoundKind kind) => PlaybackItem(
    key: PlaybackItemKey('here', id),
    kind: kind,
    media: MediaKey.remote(id),
    mimeType: 'audio/ogg',
    duration: const Duration(minutes: 1),
  );
  final voice = item('voice', SoundKind.voiceMessage);
  final song = item('song', SoundKind.music);
  final songs = [song, item('second', SoundKind.music)];
  const seconds = Duration(seconds: 1);

  late FakeSharedPlayer player;
  late FakeNowPlayingSurface surface;
  late Map<PlaybackItemKey, _Details> details;
  late List<PlaybackItem> opened;
  late Duration now;

  NowPlayingPublisher publish({
    NowPlayingPolicy policy = NowPlayingPolicy.$Android,
    Set<NowPlayingControl>? controls,
    bool opens = true,
  }) {
    surface = FakeNowPlayingSurface(controls: controls);
    final publisher = NowPlayingPublisher(
      player: player,
      surface: surface,
      detailsOf: (item) =>
          details[item.key] ??= _Details(NowPlayingDetails(title: item.key.id)),
      policy: policy,
      onOpen: opens ? opened.add : null,
      clock: () => now,
    );
    addTearDown(publisher.dispose);
    return publisher;
  }

  NowPlayingState$Shown shown() {
    expect(surface.state, isA<NowPlayingState$Shown>());
    return surface.state as NowPlayingState$Shown;
  }

  setUp(() {
    player = FakeSharedPlayer();
    details = {};
    opened = [];
    now = Duration.zero;
  });

  test('N-01 an item that starts is shown, once', () async {
    publish();
    await pumpEventQueue();
    expect(surface.shown, isEmpty);
    player.play(song);
    await pumpEventQueue();
    expect(surface.shown, hasLength(1));
    expect(shown().item, song);
    expect(shown().details.title, 'song');
    expect(shown().status, NowPlayingStatus.playing);
    expect(shown().duration, const Duration(minutes: 1));
  });

  test('N-02 an item of a kind that is not shown hides the entry', () async {
    publish(policy: NowPlayingPolicy.$IOS);
    player.play(voice);
    await pumpEventQueue();
    expect(surface.shown, isEmpty);
    player.voice.close();
    player.play(song);
    await pumpEventQueue();
    expect(shown().item, song);
    player.play(voice);
    await pumpEventQueue();
    expect(surface.state, const NowPlayingState.hidden());
  });

  test('N-03 a voice takes the entry and gives it back', () async {
    publish();
    player.play(song);
    player.play(voice);
    await pumpEventQueue();
    expect(shown().item, voice);
    player.voice.close();
    await pumpEventQueue();
    expect(shown().item, song);
  });

  test('N-04 a voice that stands keeps the entry from music', () async {
    publish(policy: NowPlayingPolicy.$Linux);
    player
      ..play(song)
      ..play(voice)
      ..voice.pause();
    await pumpEventQueue();
    expect(shown().item, voice);
  });

  for (final (row, name, create, status, rate) in [
    (
      'N-01',
      'playing',
      PlaybackSlotState$Playing(song, speed: 1.5),
      NowPlayingStatus.playing,
      1.5,
    ),
    (
      'N-05',
      'loading',
      PlaybackSlotState$Loading(song, speed: 1.5),
      NowPlayingStatus.loading,
      0,
    ),
    (
      'N-06',
      'paused',
      PlaybackSlotState$Paused(song, speed: 1.5),
      NowPlayingStatus.paused,
      0,
    ),
    (
      'N-07',
      'failed',
      PlaybackSlotState$Failed(song, PlaybackProblem.unplayable, speed: 1.5),
      NowPlayingStatus.paused,
      0,
    ),
  ]) {
    test('$row what is $name is shown so', () async {
      publish();
      player.music.show(create);
      await pumpEventQueue();
      expect(shown().status, status);
      expect(shown().rate, rate);
      expect(shown().speed, 1.5);
    });
  }

  test('N-08 an entry whose item left is hidden', () async {
    publish();
    player.play(song);
    await pumpEventQueue();
    player.music.close();
    await pumpEventQueue();
    expect(surface.state, const NowPlayingState.hidden());
    expect(surface.shown, hasLength(2));
  });

  test('N-10 a seek is told, played or paused', () async {
    publish();
    player.play(song, startAt: seconds * 5);
    await pumpEventQueue();
    expect(shown().position, seconds * 5);
    player.music.seekTo(seconds * 30);
    await pumpEventQueue();
    expect(shown().position, seconds * 30);
    player.music.pause();
    await pumpEventQueue();
    player.music.seekTo(const Duration(milliseconds: 30200));
    await pumpEventQueue();
    expect(shown().position, const Duration(milliseconds: 30200));
  });

  test('N-09 nothing is told while time goes and bytes come', () async {
    publish();
    player.play(song);
    player.music.setSpeed(2);
    await pumpEventQueue();
    expect(surface.shown, hasLength(1));
    for (var played = 1; played <= 20; played++) {
      now = seconds * played;
      player.music.show(
        PlaybackSlotState$Playing(
          song,
          speed: 2,
          position: seconds * 2 * played + const Duration(milliseconds: 300),
          duration: song.duration,
          buffered: [PlayerTimeRange(Duration.zero, seconds * (30 + played))],
        ),
      );
      await pumpEventQueue();
    }
    expect(surface.shown, hasLength(1));
  });

  test('N-11 speed, repeat, neighbours and length are told', () async {
    publish(policy: NowPlayingPolicy.$Linux);
    player.play(song);
    await pumpEventQueue();
    player.music.setSpeed(1.5);
    await pumpEventQueue();
    expect(shown().speed, 1.5);
    player.music.setRepeat(PlaybackRepeat.one);
    await pumpEventQueue();
    expect(shown().repeat, PlaybackRepeat.one);
    expect(shown().controls, isNot(contains(NowPlayingControl.next)));
    player.play(song, queue: PlaybackList(songs));
    await pumpEventQueue();
    expect(shown().controls, contains(NowPlayingControl.next));
    expect(shown().controls, isNot(contains(NowPlayingControl.previous)));
    player.music.show(
      PlaybackSlotState$Playing(song, duration: const Duration(minutes: 2)),
    );
    await pumpEventQueue();
    expect(shown().duration, const Duration(minutes: 2));
  });

  test('steps are offered without a neighbour where they need none', () async {
    publish();
    player.play(song);
    await pumpEventQueue();
    expect(
      shown().controls,
      containsAll([NowPlayingControl.next, NowPlayingControl.previous]),
    );
  });

  test('only what the policy and the system both have is offered', () async {
    publish(
      policy: const NowPlayingPolicy(
        controls: {
          SoundKind.music: {
            NowPlayingControl.playPause,
            NowPlayingControl.seek,
          },
        },
      ),
      controls: {NowPlayingControl.playPause, NowPlayingControl.stop},
    );
    player.play(song);
    await pumpEventQueue();
    expect(shown().controls, {NowPlayingControl.playPause});
  });

  for (final (name, length) in [
    ('not known', null),
    ('nothing', Duration.zero),
  ]) {
    test('a seek is not offered while the length is $name', () async {
      publish(policy: NowPlayingPolicy.$Windows);
      final item = PlaybackItem(
        key: const PlaybackItemKey('here', 'stream'),
        kind: SoundKind.music,
        media: const MediaKey.remote('stream'),
        mimeType: 'audio/mpeg',
        duration: length,
      );
      player.play(item, startAt: seconds * 3);
      await pumpEventQueue();
      expect(shown().controls, contains(NowPlayingControl.playPause));
      expect(shown().controls, isNot(contains(NowPlayingControl.seek)));
      expect(surface.send(NowPlayingCommand.seekTo(seconds * 20)), isFalse);
      expect(player.music.position, seconds * 3);

      player.music.show(
        PlaybackSlotState$Playing(item, duration: const Duration(minutes: 2)),
      );
      await pumpEventQueue();
      expect(shown().controls, contains(NowPlayingControl.seek));
    });
  }

  test('opening is offered when the host has an answer', () async {
    publish(opens: false);
    player.play(song);
    await pumpEventQueue();
    expect(shown().controls, isNot(contains(NowPlayingControl.open)));
  });

  test('N-12 the volume is told where it is offered', () async {
    publish(policy: NowPlayingPolicy.$Linux);
    player
      ..setVolume(0.5)
      ..play(song);
    await pumpEventQueue();
    expect(shown().volume, 0.5);
    player.setMuted(muted: true);
    await pumpEventQueue();
    expect(shown().volume, 0);
  });

  test('N-12 the volume is not told where it is not offered', () async {
    publish();
    player.play(song);
    await pumpEventQueue();
    player.setVolume(0.5);
    await pumpEventQueue();
    expect(surface.shown, hasLength(1));
    expect(shown().volume, isNull);
  });

  test('N-13 a cover that comes later is told', () async {
    publish();
    player.play(song);
    await pumpEventQueue();
    const cover = NowPlayingCover.file('cover.jpg');
    details[song.key]!.value = const NowPlayingDetails(
      title: 'song',
      cover: cover,
    );
    await pumpEventQueue();
    expect(shown().details.cover, cover);
  });

  test('N-14 the details of an item that left are let go', () async {
    publish();
    player.play(song);
    await pumpEventQueue();
    expect(details[song.key]!.isWatched, isTrue);
    player.play(voice);
    await pumpEventQueue();
    expect(shown().details.title, 'voice');
    expect(details[song.key]!.isWatched, isFalse);
    player.voice.close();
    player.music.close();
    await pumpEventQueue();
    expect(details[voice.key]!.isWatched, isFalse);
  });

  test('N-21 play and pause are the slot’s', () async {
    publish();
    player.play(song);
    await pumpEventQueue();
    expect(surface.press(const NowPlayingCommand.pause()), isTrue);
    expect(player.music.state.value.isOn, isFalse);
    expect(surface.press(const NowPlayingCommand.play()), isTrue);
    expect(player.music.state.value.isOn, isTrue);
  });

  test('N-20 a command that is not offered does nothing', () async {
    publish(policy: NowPlayingPolicy.$IOS);
    player.play(voice);
    await pumpEventQueue();
    expect(surface.send(const NowPlayingCommand.pause()), isFalse);
    expect(player.voice.state.value.isOn, isTrue);
  });

  test('N-20 a command that comes as the entry changes hands acts on what is '
      'there now', () async {
    publish(policy: NowPlayingPolicy.$IOS);
    player.play(song);
    await pumpEventQueue();
    player.play(voice);
    expect(surface.send(const NowPlayingCommand.pause()), isFalse);
    expect(player.voice.state.value.isOn, isTrue);
    expect(player.music.state.value.isOn, isTrue);
  });

  test('N-23 a toggle pauses what is on and plays the rest', () async {
    publish();
    player.music.show(PlaybackSlotState$Loading(song));
    await pumpEventQueue();
    expect(surface.press(const NowPlayingCommand.toggle()), isTrue);
    expect(player.music.state.value, isA<PlaybackSlotState$Paused>());
    surface.press(const NowPlayingCommand.toggle());
    expect(player.music.state.value, isA<PlaybackSlotState$Playing>());
  });

  test('N-24 stop closes the slot', () async {
    publish();
    player.play(voice);
    await pumpEventQueue();
    expect(surface.press(const NowPlayingCommand.stop()), isTrue);
    expect(player.voice.state.value.item, isNull);
    await pumpEventQueue();
    expect(surface.state, const NowPlayingState.hidden());
  });

  test('N-25 next and previous are the slot’s', () async {
    publish();
    player.play(song, queue: PlaybackList(songs));
    await pumpEventQueue();
    expect(surface.press(const NowPlayingCommand.next()), isTrue);
    expect(player.music.state.value.item, songs[1]);
    surface.press(const NowPlayingCommand.next());
    expect(player.music.state.value.item, songs[1]);
    surface.press(const NowPlayingCommand.previous());
    expect(player.music.state.value.item, song);
  });

  test('N-26 a seek stays inside the item', () async {
    publish();
    player.play(song);
    await pumpEventQueue();
    expect(surface.press(NowPlayingCommand.seekTo(seconds * 20)), isTrue);
    expect(player.music.position, seconds * 20);
    surface.press(NowPlayingCommand.seekTo(seconds * 90));
    expect(player.music.position, seconds * 60);
    surface.press(NowPlayingCommand.seekTo(seconds * -5));
    expect(player.music.position, Duration.zero);
  });

  test(
    'N-26 a short seek from outside is answered with the position',
    () async {
      publish();
      player.play(song);
      await pumpEventQueue();
      surface.press(
        const NowPlayingCommand.seekTo(Duration(milliseconds: 400)),
      );
      await pumpEventQueue();
      expect(shown().position, const Duration(milliseconds: 400));
    },
  );

  test('N-27 a skip goes from where the item is now', () async {
    publish(policy: NowPlayingPolicy.$MacOS);
    player.play(song);
    await pumpEventQueue();
    expect(shown().skipBy, seconds * 15);
    player.music.position = seconds * 20;
    expect(surface.press(NowPlayingCommand.skip(seconds * 15)), isTrue);
    expect(player.music.position, seconds * 35);
    surface.press(NowPlayingCommand.skip(seconds * -50));
    expect(player.music.position, Duration.zero);
  });

  test(
    'N-28 repeat, speed and volume are the slot’s and the player’s',
    () async {
      player = FakeSharedPlayer(
        policy: const SharedPlayerPolicy(
          speeds: PlaybackSpeeds(offered: [1, 3], fastest: 3),
        ),
      );
      publish(
        policy: NowPlayingPolicy(
          controls: {SoundKind.music: NowPlayingControl.values.toSet()},
        ),
      );
      player.play(song);
      await pumpEventQueue();
      expect(shown().speeds, [1, 3]);
      expect(
        surface.press(const NowPlayingCommand.setRepeat(PlaybackRepeat.all)),
        isTrue,
      );
      expect(player.music.state.value.repeat, PlaybackRepeat.all);
      expect(surface.press(const NowPlayingCommand.setSpeed(3)), isTrue);
      expect(player.music.state.value.speed, 3);
      player.setMuted(muted: true);
      expect(surface.press(const NowPlayingCommand.setVolume(0.4)), isTrue);
      expect(player.volume.value.level, 0.4);
      expect(player.volume.value.isMuted, isFalse);
    },
  );

  test('N-29 the host is asked to open the item', () async {
    publish();
    player.play(voice);
    await pumpEventQueue();
    expect(surface.press(const NowPlayingCommand.open()), isTrue);
    expect(opened, [voice]);
  });

  test(
    'N-15, N-16 a locked app hides the entry until it is unlocked',
    () async {
      final publisher = publish(policy: NowPlayingPolicy.$Linux);
      player.play(song);
      await pumpEventQueue();
      publisher.setLocked(locked: true);
      await pumpEventQueue();
      expect(surface.state, isA<NowPlayingState$Hidden>());
      expect(surface.send(const NowPlayingCommand.pause()), isFalse);
      publisher.setLocked(locked: false);
      await pumpEventQueue();
      expect(shown().item, song);
    },
  );

  test('N-15 the entry stays over the lock where the policy says so', () async {
    final publisher = publish();
    player.play(song);
    await pumpEventQueue();
    publisher.setLocked(locked: true);
    await pumpEventQueue();
    expect(surface.shown, hasLength(1));
  });

  test('V-35 what is on keeps the app awake, a round the screen too', () async {
    final publisher = publish(policy: NowPlayingPolicy.$MacOS);
    const app = {NowPlayingWake.app};
    player.play(song);
    await pumpEventQueue();
    expect(surface.state.wakes, app);
    player.play(item('round', SoundKind.roundMessage));
    await pumpEventQueue();
    expect(surface.state.wakes, {NowPlayingWake.app, NowPlayingWake.screen});
    player.voice.pause();
    await pumpEventQueue();
    expect(surface.state.wakes, app, reason: 'the music plays on under it');
    publisher.setLocked(locked: true);
    await pumpEventQueue();
    expect(surface.state, const NowPlayingState.hidden(wakes: app));
    player.music.pause();
    await pumpEventQueue();
    expect(surface.state, const NowPlayingState.hidden());
  });

  test('V-35 what comes back by itself keeps the app awake while it waits, '
      'and not the screen', () async {
    publish();
    final round = item('round', SoundKind.roundMessage);
    for (final (comesBack, wakes) in [
      (true, {NowPlayingWake.app}),
      (false, <NowPlayingWake>{}),
    ]) {
      player.voice.show(PlaybackSlotState$Paused(round, comesBack: comesBack));
      await pumpEventQueue();
      expect(shown().status, NowPlayingStatus.paused);
      expect(surface.state.wakes, wakes, reason: 'comes back: $comesBack');
    }
  });

  test('what plays already is shown by a new publisher', () async {
    player.play(song);
    publish();
    await pumpEventQueue();
    expect(shown().item, song);
  });

  test('N-17 nothing is told or taken once disposed', () async {
    final publisher = publish();
    player.play(song);
    await pumpEventQueue();
    player.music.pause();
    publisher.dispose();
    await pumpEventQueue();
    expect(surface.isDisposed, isTrue);
    expect(surface.shown, hasLength(1));
    expect(details[song.key]!.isWatched, isFalse);
    player.play(voice);
    publisher.setLocked(locked: true);
    await pumpEventQueue();
    expect(details, isNot(contains(voice.key)));
    publisher.dispose();
  });

  test('N-28 shuffle goes back to the order there was before', () async {
    publish();
    player
      ..play(song)
      ..music.setOrder(PlaybackOrder.reversed);
    await pumpEventQueue();
    expect(shown().isShuffled, isFalse);
    surface.press(const NowPlayingCommand.setShuffled(shuffled: true));
    expect(player.music.state.value.order, PlaybackOrder.shuffled);
    await pumpEventQueue();
    expect(shown().isShuffled, isTrue);
    surface.press(const NowPlayingCommand.setShuffled(shuffled: false));
    expect(player.music.state.value.order, PlaybackOrder.reversed);
  });

  test('a speed is offered for an item that takes one', () async {
    player = FakeSharedPlayer(
      policy: const SharedPlayerPolicy(
        speeds: PlaybackSpeeds(
          from: {PlaybackSlotKind.music: Duration(minutes: 10)},
        ),
      ),
    );
    publish(
      policy: const NowPlayingPolicy(
        controls: {
          SoundKind.music: {NowPlayingControl.speed},
        },
      ),
    );
    player.play(song);
    await pumpEventQueue();
    expect(shown().controls, isEmpty);
    player.music.show(
      PlaybackSlotState$Playing(song, duration: const Duration(minutes: 11)),
    );
    await pumpEventQueue();
    expect(shown().controls, {NowPlayingControl.speed});
  });

  test('N-28 shuffle chosen in the app goes back to the order before '
      'too', () async {
    publish();
    player
      ..play(song)
      ..music.setOrder(PlaybackOrder.reversed);
    await pumpEventQueue();
    player.play(voice);
    await pumpEventQueue();
    player.voice.close();
    player.music.setOrder(PlaybackOrder.shuffled);
    await pumpEventQueue();
    surface.press(const NowPlayingCommand.setShuffled(shuffled: false));
    expect(player.music.state.value.order, PlaybackOrder.reversed);
  });

  test('a publisher without a policy has the preset of its platform', () {
    final publisher = NowPlayingPublisher(
      player: player,
      surface: FakeNowPlayingSurface(),
      detailsOf: (item) => ValueNotifier(const NowPlayingDetails(title: '')),
    );
    addTearDown(publisher.dispose);
    expect(publisher.policy, NowPlayingPolicy.of(defaultTargetPlatform));
  });
}

final class _Details extends ValueNotifier<NowPlayingDetails> {
  _Details(super.value);

  bool get isWatched => hasListeners;
}

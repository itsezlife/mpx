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
      detailsOf: (item) => details[item.key] ??= _Details(
        NowPlayingDetails(title: item.key.id),
      ),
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
      PlaybackSlotState$Failed(
        song,
        PlaybackProblem.unplayable,
        speed: 1.5,
      ),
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
          SoundKind.music: {NowPlayingControl.playPause, NowPlayingControl.seek},
        },
      ),
      controls: {NowPlayingControl.playPause, NowPlayingControl.stop},
    );
    player.play(song);
    await pumpEventQueue();
    expect(shown().controls, {NowPlayingControl.playPause});
  });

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
}

final class _Details extends ValueNotifier<NowPlayingDetails> {
  _Details(super.value);

  bool get isWatched => hasListeners;
}

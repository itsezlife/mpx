import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';
import 'package:mpx_player_example/local_media.dart';

import 'muted_backend.dart';

/// The media controls of an Android phone, read and pressed from the system's
/// side; see the README. Nothing is heard.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    runApp(
      const ColoredBox(
        color: Color(0xFFFFFFFF),
        child: Center(
          child: Text(
            'Testing the media controls, muted',
            textDirection: TextDirection.ltr,
            style: TextStyle(color: Color(0xFF000000), fontSize: 20),
          ),
        ),
      ),
    );
  });

  group('AndroidNowPlayingSurface, by the contract:', () {
    NowPlayingSurfaceContract.run(
      () => NowPlayingSurfaceSubject(
        surface: AndroidNowPlayingSurface(),
        read: _System.read,
        press: _System.press,
        wakes: _System.wakes,
      ),
    );
  });

  const song = PlaybackItem(
    key: PlaybackItemKey('test', 'song'),
    kind: SoundKind.music,
    media: LocalMedia.clip,
    mimeType: 'audio/mp4',
  );

  group('AndroidNowPlayingSurface', () {
    const staysFor = Duration(seconds: 2);
    late AndroidNowPlayingSurface surface;
    final heard = <NowPlayingCommand>[];

    setUp(() {
      heard.clear();
      surface =
          AndroidNowPlayingSurface(
            look: const AndroidNowPlayingLook(
              staysFor: staysFor,
              words: AndroidNowPlayingWords(stop: 'Halt', channel: 'Sound'),
            ),
          )..attach((command) {
            heard.add(command);
            return true;
          });
    });
    tearDown(() => surface.dispose());

    NowPlayingState state({
      NowPlayingStatus status = NowPlayingStatus.playing,
      Set<NowPlayingControl>? controls,
      NowPlayingCover? cover,
      Set<NowPlayingWake>? wakes,
      bool isShuffled = false,
    }) => NowPlayingState$Shown(
      item: song,
      details: NowPlayingDetails(
        title: 'A song',
        performer: 'A band',
        album: 'An album',
        cover: cover,
      ),
      status: status,
      position: const Duration(seconds: 5),
      duration: const Duration(minutes: 3),
      controls:
          controls ?? NowPlayingPolicy.$Android.controls[SoundKind.music]!,
      isShuffled: isShuffled,
      wakes:
          wakes ?? {if (status == NowPlayingStatus.playing) NowPlayingWake.app},
    );

    testWidgets('has an entry with a title, buttons and a way to put it away', (
      _,
    ) async {
      surface.show(state());
      final entry = (await _System.entry())!['entry']! as Map;
      expect(entry, containsPair('title', 'A song'));
      expect(entry, containsPair('text', 'A band'));
      expect(entry['buttons'], containsAll(['Previous', 'Pause', 'Next']));
      expect(entry['compact'], hasLength(3));
      expect(entry, containsPair('isOngoing', true));

      await _System.button('Next');
      expect(heard, [const NowPlayingCommand.next()]);
      heard.clear();
      await _System.swipe();
      expect(heard, [const NowPlayingCommand.stop()]);
    });

    testWidgets('takes the look and the controls it is given', (_) async {
      surface.dispose();
      surface =
          AndroidNowPlayingSurface(
            look: const AndroidNowPlayingLook(
              buttons: [NowPlayingControl.playPause, NowPlayingControl.stop],
              compactButtons: {NowPlayingControl.playPause},
              words: AndroidNowPlayingWords(stop: 'Halt'),
            ),
          )..attach((command) {
            heard.add(command);
            return true;
          });
      surface.show(state());
      final entry = (await _System.entry())!;
      expect((entry['entry']! as Map)['buttons'], ['Pause', 'Halt']);
      expect(entry['customs'], ['Halt']);
      await _System.button('Halt');
      expect(heard, [const NowPlayingCommand.stop()]);
    });

    testWidgets('has the song, its album and its cover for the system', (
      _,
    ) async {
      surface.show(state(cover: await _Pictures.wide()));
      await _System.settle();
      final entry = (await _System.entry())!;
      expect(entry['album'], 'An album');
      final [width as int, height as int] = entry['picture']! as List;
      expect(width / height, closeTo(2, 0.1));
      expect((entry['entry']! as Map)['hasPicture'], isTrue);
      // What is shown next has none.
      surface.show(state());
      expect((await _System.entry())!['picture'], isNull);
    });

    testWidgets('its service stays a while after a pause, then goes; the entry '
        'stays', (_) async {
      surface.show(state());
      expect(await _System.isInForeground(), isTrue);
      surface.show(state(status: NowPlayingStatus.paused));
      expect(await _System.isInForeground(), isTrue);
      await Future<void>.delayed(staysFor);
      expect(await _System.isInForeground(), isNull);
      expect((await _System.read())!.title, 'A song');
      expect(((await _System.entry())!['entry']! as Map)['isOngoing'], isFalse);
    });

    testWidgets('a second start of the service has the same session', (
      _,
    ) async {
      surface.show(state());
      await _System.settle();
      await _System.isSameSession();
      surface.show(const NowPlayingState.hidden());
      expect(await _System.isInForeground(), isNull);
      surface.show(state());
      expect(await _System.isInForeground(), isTrue);
      expect(await _System.isSameSession(), isTrue);
    });

    testWidgets('a service told to go before it came goes', (_) async {
      surface
        ..show(state())
        ..show(const NowPlayingState.hidden());
      await _System.settle();
      expect(await _System.isInForeground(), isNull);
      expect(await _System.read(), isNull);
    });

    // Out of sight only the system's screens may bring the app back, not the
    // app that asks here.
    testWidgets('an entry tapped opens the item', (_) async {
      surface.show(state());
      await _System.settle();
      await _System.tap();
      expect(heard, [const NowPlayingCommand.open()]);
    });
  });

  testWidgets('a shared player goes on out of sight, and obeys the entry', (
    _,
  ) async {
    final media = await LocalMedia.start();
    final sounds = SoundPolicies.of(SoundPlatform.android);
    final arbiter = PolicySoundArbiter(
      policy: sounds,
      hands: PlatformSoundHands.forPlatform()!,
    );
    final player = PolicySharedPlayer(
      backends: PlayerBackends(
        table: PlayerEngineTable.of(defaultTargetPlatform),
        backends: {PlayerEngineKind.system: MutedBackend(media.backend)},
      ),
      arbiter: arbiter,
      policy: SharedPlayerPolicy.of(SoundPlatform.android),
      routes: sounds.routes,
    );
    final opened = <PlaybackItem>[];
    final publisher = NowPlayingPublisher(
      player: player,
      surface: AndroidNowPlayingSurface(
        look: const AndroidNowPlayingLook(staysFor: Duration.zero),
      ),
      detailsOf: (_) =>
          ValueNotifier(const NowPlayingDetails(title: 'A song, muted')),
      onOpen: opened.add,
    );
    addTearDown(() async {
      publisher.dispose();
      player.dispose();
      await arbiter.dispose();
      await media.close();
    });
    Future<void> until(String what, bool Function() done) async {
      for (var i = 0; i < 200; i++) {
        if (done()) return;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      fail('never: $what; ${player.music.state.value}');
    }

    player
      ..play(song)
      ..music.setRepeat(PlaybackRepeat.one);
    await until(
      'it plays',
      () => player.music.state.value is PlaybackSlotState$Playing,
    );
    expect(await _System.isInForeground(), isTrue);

    await _System.tap();
    await until('it is opened', () => opened.isNotEmpty);
    expect(opened, [song]);

    await _System.leave();
    await _System.settle();
    var isMoving = 0;
    for (var i = 0, last = player.music.position; i < 10; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (player.music.position != last) isMoving++;
      last = player.music.position;
    }
    expect(isMoving, greaterThan(8), reason: 'it plays on out of sight');

    // As the lock screen and a headset do.
    await _System.pause();
    expect(player.music.state.value, isA<PlaybackSlotState$Paused>());
    final stood = player.music.position;
    expect((await _System.read())!.isPlaying, isFalse);
    expect(await _System.isInForeground(), isNull);
    expect(player.music.position, stood, reason: 'its player stands too');

    // Gone out of sight, the service may not come again: what plays now plays
    // while the system lets the app live. That is what a look's staysFor is
    // for.
    await _System.press(const NowPlayingCommand.play());
    await until(
      'it plays again',
      () => player.music.state.value is PlaybackSlotState$Playing,
    );
    await _System.press(const NowPlayingCommand.stop());
    expect(player.music.state.value, isA<PlaybackSlotState$Empty>());
    expect(await _System.read(), isNull);
    expect(await _System.isInForeground(), isNull);
  });
}

/// Pictures made here.
abstract final class _Pictures {
  /// Larger than an entry takes, and twice as wide as high.
  static Future<NowPlayingCover> wide() async {
    final recorder = PictureRecorder();
    Canvas(recorder).drawPaint(Paint()..color = const Color(0xFF3366CC));
    final image = await recorder.endRecording().toImage(1600, 800);
    final file = await image.toByteData(format: ImageByteFormat.png);
    return NowPlayingCover.bytes(
      file!.buffer.asUint8List(),
      mimeType: 'image/png',
    );
  }
}

/// The system's side of the app's entry.
abstract final class _System {
  static const MethodChannel _probe = MethodChannel(
    'dev.mpx.now_playing_probe',
  );

  /// Posting a notification and starting a service take the system a moment.
  static Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 500));

  static Future<Map<Object?, Object?>?> entry() async {
    await settle();
    return _probe.invokeMapMethod('read');
  }

  static Future<NowPlayingReading?> read() async {
    final entry = await _System.entry();
    if (entry == null) return null;
    final isPlaying = entry['isPlaying']! as bool;
    return NowPlayingReading(
      title: entry['title']! as String,
      performer: entry['performer'] as String?,
      isPlaying: isPlaying,
      duration: Duration(milliseconds: entry['duration']! as int),
      position: Duration(milliseconds: entry['position']! as int),
      rate: isPlaying ? entry['speed']! as double : 0,
      controls: {
        for (final name in entry['controls']! as List)
          NowPlayingControl.values.byName(name as String),
      },
    );
  }

  static Future<void> press(NowPlayingCommand command) async {
    await settle();
    final (name, value) = switch (command) {
      NowPlayingCommand$Play() => ('play', null),
      NowPlayingCommand$Pause() => ('pause', null),
      NowPlayingCommand$Toggle() => throw UnsupportedError('no such button'),
      NowPlayingCommand$Stop() => ('stop', null),
      NowPlayingCommand$Previous() => ('previous', null),
      NowPlayingCommand$Next() => ('next', null),
      NowPlayingCommand$SeekTo(:final position) => (
        'seekTo',
        position.inMilliseconds,
      ),
      NowPlayingCommand$Skip(:final amount) => (
        amount.isNegative ? 'back' : 'forward',
        null,
      ),
      NowPlayingCommand$SetRepeat(:final repeat) => (
        'setRepeat',
        switch (repeat) {
          PlaybackRepeat.off => 0,
          PlaybackRepeat.one => 1,
          PlaybackRepeat.all => 2,
        },
      ),
      NowPlayingCommand$SetShuffled(:final shuffled) => (
        'setShuffled',
        shuffled,
      ),
      NowPlayingCommand$SetSpeed(:final speed) => ('setSpeed', speed),
      NowPlayingCommand$SetVolume(:final level) => ('setVolume', level),
      NowPlayingCommand$Open() => ('open', null),
    };
    await _probe.invokeMethod<void>('press', {'name': name, 'value': value});
    await settle();
  }

  /// Whether the service is in the foreground; null when it does not run.
  static Future<bool?> isInForeground() async {
    await settle();
    final service = await _probe.invokeMapMethod<String, Object?>('service');
    return service?['isInForeground'] as bool?;
  }

  /// Whether the entry's session is the one this was asked about last.
  static Future<bool> isSameSession() async =>
      (await _probe.invokeMethod<bool>('isSameSession'))!;

  static Future<void> _finger(String what, [String? title]) async {
    final isThere = await _probe.invokeMethod<bool>(what, {'title': title});
    expect(isThere, isTrue, reason: '$what $title: the entry has it');
    await settle();
  }

  /// Pauses through the system's own media session service.
  static Future<void> pause() => _finger('systemPause');

  /// Presses the entry itself.
  static Future<void> tap() => _finger('tap');

  /// Puts the entry away.
  static Future<void> swipe() => _finger('swipe');

  /// Presses the entry's button [title].
  static Future<void> button(String title) => _finger('button', title);

  /// Sends the app out of sight, as its user's home button does.
  static Future<void> leave() => _probe.invokeMethod<void>('leave');

  static Future<Set<NowPlayingWake>> wakes() async {
    await settle();
    return {
      for (final name in (await _probe.invokeListMethod<String>('wakes'))!)
        NowPlayingWake.values.byName(name),
    };
  }
}

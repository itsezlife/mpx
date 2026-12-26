import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';
import 'package:mpx_player_example/local_media.dart';

/// Whether to run what needs the app sent out of sight by hand; see the README.
const bool _background = bool.fromEnvironment('BACKGROUND');

/// The media controls of iOS and macOS, read and pressed from the system's side;
/// see the README.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('AppleNowPlayingSurface, by the contract:', () {
    NowPlayingSurfaceContract.run(
      () => NowPlayingSurfaceSubject(
        surface: AppleNowPlayingSurface(),
        read: _System.read,
        press: _System.press,
        wakes: Platform.isMacOS ? _System.wakes : null,
      ),
    );
  });

  group('AppleNowPlayingSurface', () {
    late AppleNowPlayingSurface surface;
    late List<NowPlayingCommand> commands;
    setUp(() {
      commands = [];
      surface = AppleNowPlayingSurface()
        ..attach((command) {
          commands.add(command);
          return true;
        });
    });
    tearDown(() => surface.dispose());

    test('says how far, how fast and what repeats', () async {
      surface.show(
        _shown(
          skipBy: const Duration(seconds: 10),
          repeat: PlaybackRepeat.all,
          isShuffled: true,
        ),
      );
      var offered = await _System.offered();
      expect(offered['skip'], [10]);
      expect(offered['speeds'], [1, 1.5, 2]);
      expect(offered['repeat'], 2);
      expect(offered['shuffle'], 1);
      surface.show(_shown());
      offered = await _System.offered();
      expect(offered['skip'], [15]);
      expect(offered['repeat'], 0);
      expect(offered['shuffle'], 0);
    });

    test('leaves no command disabled for who comes after it', () async {
      surface.show(_shown(controls: {NowPlayingControl.playPause}));
      expect((await _System.offered())['disabled'], contains('next'));
      surface.dispose();
      expect((await _System.offered())['disabled'], isEmpty);
    });

    group('a cover', () {
      late Uint8List wide;
      late HttpServer origin;
      late Uri slow;
      setUpAll(() async {
        wide = await _png(1600, 800);
        origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        slow = Uri.parse('http://127.0.0.1:${origin.port}/cover');
        origin.listen((request) async {
          await Future<void>.delayed(const Duration(seconds: 1));
          request.response
            ..headers.contentType = ContentType('image', 'png')
            ..add(wide);
          await request.response.close();
        });
      });
      tearDownAll(() => origin.close(force: true));

      Future<Object?> artwork() async => (await _System.info())!['artwork'];
      Future<void> untilArtwork() async {
        for (var i = 0; i < 100; i++) {
          if (await artwork() != null) return;
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        fail('no picture came');
      }

      NowPlayingState$Shown shown(
        NowPlayingCover? cover, {
        String title = '1',
      }) => _shown(
        details: NowPlayingDetails(title: title, cover: cover),
      );

      test('of bytes is shown, no larger than it needs to be', () async {
        surface.show(shown(NowPlayingCover.bytes(wide, mimeType: 'image/png')));
        await untilArtwork();
        expect(await artwork(), [640, 320]);
      });

      test('of a file is shown', () async {
        final folder = await Directory.systemTemp.createTemp('cover #1');
        addTearDown(() => folder.delete(recursive: true));
        final file = File('${folder.path}/a cover.png');
        await file.writeAsBytes(await _png(300, 300));
        surface.show(shown(NowPlayingCover.file(file.path)));
        await untilArtwork();
        expect(await artwork(), [300, 300]);
      });

      test('that comes late leaves the position where it is by then', () async {
        surface.show(shown(NowPlayingCover.uri(slow)));
        await untilArtwork();
        expect((await _System.info())!['position'], greaterThan(20.9));
      });

      test('that comes after its item left is not shown', () async {
        surface
          ..show(shown(NowPlayingCover.uri(slow)))
          ..show(shown(null, title: '2'));
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        expect(await artwork(), isNull);
      });

      test('stays while anything else changes, and goes with it', () async {
        final cover = NowPlayingCover.bytes(wide, mimeType: 'image/png');
        surface.show(shown(cover));
        await untilArtwork();
        surface.show(shown(cover, title: 'The next of the album'));
        expect(await artwork(), isNotNull);
        surface.show(shown(null));
        expect(await artwork(), isNull);
      });

      test('that is no picture is none', () async {
        surface.show(
          shown(NowPlayingCover.bytes(Uint8List(100), mimeType: 'image/png')),
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(await artwork(), isNull);
        expect((await _System.read())!.title, '1');
      });
    });

    test('keeps the screen of an iPhone on', () async {
      expect(await _System.idleTimerIsOff(), isFalse);
      surface.show(_shown(wakes: {NowPlayingWake.screen}));
      expect(await _System.idleTimerIsOff(), isTrue);
      surface.show(_shown(wakes: {NowPlayingWake.app}));
      expect(await _System.idleTimerIsOff(), isFalse);
    }, skip: !Platform.isIOS);
  });

  group('a NowPlayingPublisher over the real player', () {
    late LocalMedia media;
    late PolicySoundArbiter arbiter;
    late PolicySharedPlayer player;
    late NowPlayingPublisher publisher;

    PlaybackItem file(MediaKey$Remote key, SoundKind kind) => PlaybackItem(
      key: PlaybackItemKey('test', key.id),
      kind: kind,
      media: key,
      mimeType: LocalMedia.mimeTypeOf(key),
    );
    final song = file(LocalMedia.mp3, SoundKind.music);
    final next = file(LocalMedia.m4a, SoundKind.music);
    final voice = file(LocalMedia.flac, SoundKind.voiceMessage);

    NowPlayingPublisher publish([NowPlayingPolicy? policy]) =>
        NowPlayingPublisher(
          player: player,
          surface: AppleNowPlayingSurface.open()!,
          policy: policy,
          detailsOf: (item) => ValueNotifier(
            NowPlayingDetails(title: item.key.id, performer: 'The host'),
          ),
        );

    setUpAll(() async => media = await LocalMedia.start());
    tearDownAll(() => media.close());
    setUp(() {
      final platform = Platform.isMacOS
          ? SoundPlatform.desktop
          : SoundPlatform.ios;
      final sounds = SoundPolicies.of(platform);
      arbiter = PolicySoundArbiter(policy: sounds, hands: AppleSoundHands());
      player = PolicySharedPlayer(
        backends: PlayerBackends(
          table: PlayerEngineTable.of(defaultTargetPlatform),
          backends: {PlayerEngineKind.system: media.backend},
        ),
        arbiter: arbiter,
        policy: SharedPlayerPolicy.of(platform),
        routes: sounds.routes,
      )..setMuted(muted: true);
      publisher = publish();
    });
    tearDown(() async {
      publisher.dispose();
      player.dispose();
      await arbiter.dispose();
    });

    Future<void> until(String what, FutureOr<bool> Function() done) async {
      for (var i = 0; i < 200; i++) {
        if (await done()) return;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      fail('never: $what; ${await _System.info()}');
    }

    Future<void> plays() => until(
      'it plays',
      () async => (await _System.read())?.isPlaying ?? false,
    );
    Future<void> stands() => until(
      'it stands',
      () async => (await _System.read())?.isPlaying == false,
    );

    testWidgets('a song is moved from outside', (_) async {
      player.play(song, queue: PlaybackList([song, next]));
      await plays();
      final reading = (await _System.read())!;
      expect(reading.title, song.key.id);
      expect(reading.performer, 'The host');
      expect(reading.duration!.inMilliseconds, closeTo(12000, 60));
      expect(reading.controls, {
        NowPlayingControl.playPause,
        NowPlayingControl.next,
        NowPlayingControl.seek,
        // A Mac offers no step to where nothing is.
        if (Platform.isIOS) NowPlayingControl.previous,
        if (Platform.isMacOS) ...{
          NowPlayingControl.stop,
          NowPlayingControl.skip,
        },
      });

      await _System.press(const NowPlayingCommand.pause());
      await stands();
      expect(player.music.state.value, isA<PlaybackSlotState$Paused>());
      await _System.press(const NowPlayingCommand.toggle());
      await plays();
      expect(player.music.state.value, isA<PlaybackSlotState$Playing>());
      await _System.press(const NowPlayingCommand.seekTo(Duration(seconds: 8)));
      await until(
        'it is there',
        () async =>
            (await _System.read())!.position! >= const Duration(seconds: 8),
      );
      expect(player.music.position, greaterThan(const Duration(seconds: 7)));
      await _System.press(const NowPlayingCommand.next());
      await until(
        'the next one',
        () async => (await _System.read())?.title == next.key.id,
      );
    });

    testWidgets('a voice is shown where the policy has it', (_) async {
      player.play(voice);
      await until(
        'it sounds',
        () => player.voice.state.value is PlaybackSlotState$Playing,
      );
      if (Platform.isIOS) {
        expect(await _System.read(), isNull);
        expect(await _System.controls(), isEmpty);
        publisher.dispose();
        publisher = publish(
          const NowPlayingPolicy(
            controls: {
              SoundKind.voiceMessage: {
                NowPlayingControl.playPause,
                NowPlayingControl.skip,
              },
            },
          ),
        );
      }
      await plays();
      expect((await _System.read())!.title, voice.key.id);
      expect(await _System.controls(), contains(NowPlayingControl.skip));
    });

    testWidgets('the entry leaves the audio session as it is', (_) async {
      const probe = MethodChannel('dev.mpx.sound_probe');
      Future<Object?> session() => probe.invokeMethod<Object?>('session');
      publisher.dispose();
      player.play(song);
      await until(
        'it sounds',
        () => player.music.state.value is PlaybackSlotState$Playing,
      );
      final before = await session();
      publisher = publish();
      await plays();
      expect(await session(), before);
      publisher.dispose();
      expect(await session(), before);
      expect(player.music.state.value, isA<PlaybackSlotState$Playing>());
    }, skip: !Platform.isIOS);

    testWidgets(
      'a song goes on out of sight, and is moved there',
      (_) async {
        player
          ..play(song)
          ..music.setRepeat(PlaybackRepeat.one);
        await plays();
        debugPrint('NOW send the app out of sight');
        bool isAway() =>
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused;
        for (var i = 0; i < 600 && !isAway(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        expect(isAway(), isTrue);
        final watch = Stopwatch()..start();
        var gap = Duration.zero;
        var ticked = watch.elapsed;
        var at = player.music.position;
        var stood = 0;
        while (watch.elapsed < const Duration(seconds: 60)) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
          final now = watch.elapsed;
          if (now - ticked > gap) gap = now - ticked;
          ticked = now;
          final position = player.music.position;
          if (position == at) stood++;
          at = position;
        }
        debugPrint(
          'NOW 60 s out of sight: ${isAway()}, the longest wait of 500 ms took '
          '${gap.inMilliseconds} ms, the position stood $stood times',
        );
        expect(isAway(), isTrue);
        expect(stood, lessThan(5));
        await _System.press(const NowPlayingCommand.pause());
        await stands();
        await _System.press(const NowPlayingCommand.play());
        await plays();
        expect(isAway(), isTrue);
        debugPrint('NOW done, bring it back');
      },
      skip: !_background,
      timeout: const Timeout(Duration(minutes: 4)),
    );
  });
}

NowPlayingState$Shown _shown({
  NowPlayingDetails details = const NowPlayingDetails(title: 'A song'),
  NowPlayingStatus status = NowPlayingStatus.playing,
  Duration position = const Duration(seconds: 20),
  Duration skipBy = const Duration(seconds: 15),
  PlaybackRepeat repeat = PlaybackRepeat.off,
  bool isShuffled = false,
  Set<NowPlayingControl>? controls,
  Set<NowPlayingWake> wakes = const {},
}) => NowPlayingState$Shown(
  item: const PlaybackItem(
    key: PlaybackItemKey('here', 'song'),
    kind: SoundKind.music,
    media: MediaKey.remote('song'),
    mimeType: 'audio/mpeg',
  ),
  details: details,
  status: status,
  controls: controls ?? NowPlayingControl.values.toSet(),
  position: position,
  duration: const Duration(minutes: 3),
  speeds: const [1, 1.5, 2],
  skipBy: skipBy,
  repeat: repeat,
  isShuffled: isShuffled,
  wakes: wakes,
);

Future<Uint8List> _png(int width, int height) async {
  final recorder = PictureRecorder();
  Canvas(recorder).drawColor(const Color(0xFF3366CC), BlendMode.src);
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

/// What the system holds of this app's media controls.
abstract final class _System {
  static const MethodChannel _probe = MethodChannel(
    'dev.mpx.now_playing_probe',
  );

  static Future<Map<String, Object?>?> info() async =>
      _probe.invokeMapMethod<String, Object?>('read');

  static Future<Map<String, Object?>> offered() async =>
      (await _probe.invokeMapMethod<String, Object?>('offered'))!;

  static Duration? _time(Object? seconds) => seconds == null
      ? null
      : Duration(
          microseconds: ((seconds as double) * Duration.microsecondsPerSecond)
              .round(),
        );

  static Future<NowPlayingReading?> read() async {
    final info = await _System.info();
    if (info == null) return null;
    return NowPlayingReading(
      title: info['title']! as String,
      performer: info['performer'] as String?,
      isPlaying: info['playing']! as bool,
      controls: await controls(),
      position: _time(info['position']),
      duration: _time(info['duration']),
      rate: info['rate'] as double?,
    );
  }

  static const Map<String, NowPlayingControl> _controls = {
    'play': NowPlayingControl.playPause,
    'pause': NowPlayingControl.playPause,
    'toggle': NowPlayingControl.playPause,
    'stop': NowPlayingControl.stop,
    'previous': NowPlayingControl.previous,
    'next': NowPlayingControl.next,
    'seekTo': NowPlayingControl.seek,
    'skipForward': NowPlayingControl.skip,
    'skipBackward': NowPlayingControl.skip,
    'setRepeat': NowPlayingControl.repeat,
    'setShuffled': NowPlayingControl.shuffle,
    'setSpeed': NowPlayingControl.speed,
  };

  static Future<Set<NowPlayingControl>> controls() async => {
    for (final command in (await offered())['commands']! as List)
      _controls[command]!,
  };

  static double _seconds(Duration time) =>
      time.inMicroseconds / Duration.microsecondsPerSecond;

  // The numbers of the system's own values.
  static Future<void> press(NowPlayingCommand command) async {
    final (String name, Object? value)? button = switch (command) {
      NowPlayingCommand$Play() => ('play', null),
      NowPlayingCommand$Pause() => ('pause', null),
      NowPlayingCommand$Toggle() => ('toggle', null),
      NowPlayingCommand$Stop() => ('stop', null),
      NowPlayingCommand$Previous() => ('previous', null),
      NowPlayingCommand$Next() => ('next', null),
      NowPlayingCommand$SeekTo(:final position) => (
        'seekTo',
        _seconds(position),
      ),
      NowPlayingCommand$Skip(:final amount) => (
        amount.isNegative ? 'skipBackward' : 'skipForward',
        _seconds(amount.abs()),
      ),
      NowPlayingCommand$SetRepeat(:final repeat) => (
        'setRepeat',
        switch (repeat) {
          PlaybackRepeat.off => 1,
          PlaybackRepeat.one => 2,
          PlaybackRepeat.all => 3,
        },
      ),
      NowPlayingCommand$SetShuffled(:final shuffled) => (
        'setShuffled',
        shuffled ? 3 : 1,
      ),
      NowPlayingCommand$SetSpeed(:final speed) => ('setSpeed', speed),
      NowPlayingCommand$SetVolume() || NowPlayingCommand$Open() => null,
    };
    if (button == null) return;
    await _probe.invokeMethod<bool>('press', {
      'command': button.$1,
      'value': button.$2,
    });
    // Behind what the surface has just sent to Dart.
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }

  static Future<bool> idleTimerIsOff() async =>
      (await _probe.invokeListMethod<String>('wakes'))!.isNotEmpty;

  static Future<Set<NowPlayingWake>> wakes() async {
    final held = (await _probe.invokeListMethod<String>('wakes'))!;
    printOnFailure('$held');
    return {
      if (held.any((name) => name.contains('SystemSleep'))) NowPlayingWake.app,
      if (held.any((name) => name.contains('DisplaySleep')))
        NowPlayingWake.screen,
    };
  }
}

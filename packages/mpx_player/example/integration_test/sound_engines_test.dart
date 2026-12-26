import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_opus/mpx_opus.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/native.dart';
import 'package:mpx_player/testing.dart';
import 'package:mpx_player_example/local_media.dart';

import 'extra_output_device.dart';

/// The engines of files that are sound alone, each on this device's real output
/// and reading through the bytes cache: MP3, M4A and FLAC on the platform's own
/// player, Ogg/Opus on the PCM path. The files are too quiet to be heard; see the
/// README.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const probe = MethodChannel('dev.mpx.sound_probe');

  late LocalMedia media;

  setUpAll(() async => media = await LocalMedia.start());
  tearDownAll(() => media.close());

  Future<void> until(PlayerEngine engine, bool Function() done) async {
    for (var i = 0; i < 200; i++) {
      if (done()) return;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    fail('never happened: ${engine.state.value} at ${engine.position}');
  }

  Future<void> moves(PlayerEngine engine) async {
    final at = engine.position;
    await until(
      engine,
      () => engine.position > at + const Duration(milliseconds: 500),
    );
    expect(engine.state.value.phase, PlayerPhase.ready);
    expect(engine.state.value.playing, isTrue);
  }

  Future<PlayerEngine> ready(PlayerBackend backend, MediaKey key) async {
    final engine = backend.create(key, use: PlayerEngineUse.sound)..prepare();
    addTearDown(engine.dispose);
    await until(engine, () => engine.state.value.phase == PlayerPhase.ready);
    return engine;
  }

  // Plays, seeks both ways, ends, starts again and loops.
  Future<void> plays(PlayerBackend backend, MediaKey key) async {
    final engine = await ready(backend, key);
    expect(engine.state.value.duration!.inMilliseconds, closeTo(12000, 60));
    engine.play();
    await moves(engine);
    engine.seekTo(const Duration(seconds: 9));
    await until(engine, () => engine.position >= const Duration(seconds: 9));
    await moves(engine);
    engine.seekTo(const Duration(seconds: 2));
    await until(engine, () => engine.position < const Duration(seconds: 3));
    await moves(engine);

    engine.seekTo(const Duration(seconds: 11));
    await until(engine, () => engine.state.value.phase == PlayerPhase.ended);
    expect(engine.position, engine.state.value.duration);
    engine
      ..setLooping(looping: true)
      ..play();
    await until(
      engine,
      () =>
          engine.state.value.phase == PlayerPhase.ready &&
          engine.position < const Duration(seconds: 3),
    );
    engine.seekTo(const Duration(milliseconds: 11500));
    await until(
      engine,
      () =>
          engine.position < const Duration(seconds: 3) &&
          engine.position > Duration.zero,
    );
    expect(engine.state.value.playing, isTrue);
  }

  group("the platform's own player", () {
    for (final (name, key) in [
      ('MP3', LocalMedia.mp3),
      ('M4A', LocalMedia.m4a),
      ('FLAC', LocalMedia.flac),
    ]) {
      group(name, () {
        PlayerEngineContract.core(
          () => PlayerEngineHarness(
            backend: media.backend,
            playable: key,
            unplayable: LocalMedia.garbage,
            use: PlayerEngineUse.sound,
            settle: () =>
                Future<void>.delayed(const Duration(milliseconds: 50)),
          ),
        );

        testWidgets('plays, seeks, ends and loops', (_) async {
          await plays(media.backend, key);
        });
      });
    }

    testWidgets('plays files by each name of their type', (_) async {
      for (final (key, names) in [
        (LocalMedia.mp3, ['audio/mp3']),
        (LocalMedia.m4a, ['audio/m4a', 'audio/x-m4a']),
        (LocalMedia.flac, ['audio/x-flac']),
      ]) {
        for (final name in names) {
          final engine = media.backend.create(
            LocalMedia.typed(key, name),
            use: PlayerEngineUse.sound,
          )..prepare();
          addTearDown(engine.dispose);
          await until(
            engine,
            () => switch (engine.state.value.phase) {
              PlayerPhase.ready || PlayerPhase.failed => true,
              _ => false,
            },
          );
          expect(engine.state.value.error, isNull, reason: name);
          engine.play();
          await moves(engine);
          engine.dispose();
        }
      }
    });

    for (final (name, id) in [
      ("the system's id", ExtraOutputDevice.uid),
      ("the device layer's id", ExtraOutputDevice.layerId),
    ]) {
      testWidgets(
        'plays in a device it is sent to by $name, and on when that is taken '
        'away',
        (_) async {
          final device = ExtraOutputDevice.add();
          var isThere = true;
          addTearDown(() {
            if (isThere) device.remove();
          });
          await Future<void>.delayed(const Duration(milliseconds: 500));
          final engine = await ready(media.backend, LocalMedia.mp3);
          engine
            ..setOutput(SoundOutput.device(id))
            ..play();
          await moves(engine);
          expect(device.isRunning, isTrue);

          device.remove();
          isThere = false;
          await Future<void>.delayed(const Duration(milliseconds: 500));
          await moves(engine);
        },
        skip: !Platform.isMacOS,
      );
    }
  });

  const heard = String.fromEnvironment('SONG');
  testWidgets(
    'by ear: a song, quieter over a second, louder over a second, a seek',
    (_) async {
      final engine = await ready(media.backend, LocalMedia.songAt(heard));
      const moment = Duration(seconds: 4);
      const second = Duration(seconds: 1);
      engine.play();
      await Future<void>.delayed(moment);
      engine.setVolume(0.2, over: second);
      await Future<void>.delayed(moment);
      engine.setVolume(1, over: second);
      await Future<void>.delayed(moment);
      engine.seekTo(const Duration(seconds: 30));
      await Future<void>.delayed(moment);
      expect(engine.state.value.phase, PlayerPhase.ready);
    },
    skip: heard.isEmpty,
  );

  // Android has none: its own player reads Ogg, see sound_alone_test.dart.
  group('the PCM path', skip: Platform.isAndroid, () {
    late PolicySoundArbiter arbiter;
    late PcmPlayerBackend backend;

    setUp(() {
      arbiter = PolicySoundArbiter(
        policy: SoundPolicies.of(
          Platform.isIOS ? SoundPlatform.ios : SoundPlatform.desktop,
        ),
        hands: PlatformSoundHands.forPlatform()!,
      );
      backend = media.openPcm(files: LibopusCodec(), arbiter: arbiter);
    });
    tearDown(() async {
      backend.dispose();
      await arbiter.dispose();
    });

    PlayerEngineContract.core(
      () => PlayerEngineHarness(
        backend: backend,
        playable: LocalMedia.ogg,
        unplayable: LocalMedia.garbage,
        use: PlayerEngineUse.sound,
        settle: () => Future<void>.delayed(const Duration(milliseconds: 50)),
      ),
    );

    testWidgets('a song plays, seeks, ends and loops', (_) async {
      await plays(backend, LocalMedia.ogg);
    });

    testWidgets('its position only goes on through changes of speed', (
      _,
    ) async {
      final engine = await ready(backend, LocalMedia.ogg);
      engine.play();
      await until(engine, () => engine.position > Duration.zero);
      var last = engine.position;
      for (final speed in [1.5, 1.0, 2.0, 1.2, 2.5, 0.5, 1.0]) {
        engine.setSpeed(speed);
        final watch = Stopwatch()..start();
        while (watch.elapsedMilliseconds < 400) {
          final now = engine.position;
          expect(now, greaterThanOrEqualTo(last), reason: 'at $speed');
          last = now;
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
      }
      expect(last, greaterThan(const Duration(seconds: 3)));
    });

    testWidgets('after the sound service was reset it goes on in a new '
        'output', (_) async {
      final engine = await ready(backend, LocalMedia.ogg);
      final claim = arbiter.file(const SoundClaim(SoundKind.voiceMessage));
      addTearDown(claim.dispose);
      engine.play();
      await moves(engine);

      // As a reset leaves it: dead, and it does not say so.
      backend.players.single.breakOutput();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final at = engine.position;
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(engine.position, at);

      await probe.invokeMethod<void>('post', {
        'event': SoundSystemEvent.servicesReset.name,
        'began': true,
        'resumes': true,
        'stall': 0,
      });
      await moves(engine);
      // A Mac has no session whose service is reset.
    }, skip: !Platform.isIOS);

    testWidgets(
      'plays on when the device it was sent to is taken away',
      (_) async {
        final device = ExtraOutputDevice.add();
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final engine = await ready(backend, LocalMedia.ogg);
        engine
          ..setOutput(SoundOutput.device(ExtraOutputDevice.layerId))
          ..play();
        await moves(engine);
        expect(device.isRunning, isTrue);

        device.remove();
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await moves(engine);
      },
      skip: !Platform.isMacOS,
    );
  });
}

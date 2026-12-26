import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player_example/local_media.dart';

/// The arbiter's hands on iOS, macOS and Android, on the real channel, the
/// app's real audio session and the real audio focus. On iOS and macOS events
/// are made up: posted as the system posts them, by the probe of this example.
/// On Android a second focus request of the app takes the focus from the
/// hands'. Nothing is heard.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const probe = MethodChannel('dev.mpx.sound_probe');
  final isIOS = defaultTargetPlatform == TargetPlatform.iOS;
  final isAndroid = defaultTargetPlatform == TargetPlatform.android;
  final isApple = isIOS || defaultTargetPlatform == TargetPlatform.macOS;

  Future<void> post(
    SoundSystemEvent event, {
    bool began = true,
    bool resumes = true,
    int stall = 0,
  }) => probe.invokeMethod('post', {
    'event': event.name,
    'began': began,
    'resumes': resumes,
    'stall': stall,
  });

  Future<Map<String, Object?>> session() async =>
      (await probe.invokeMapMethod<String, Object?>('session'))!;

  Future<String> category() async => '${(await session())['category']}'
      .replaceFirst('AVAudioSessionCategory', '');

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(done(), isTrue);
  }

  Future<void> sleep(int milliseconds) =>
      Future.delayed(Duration(milliseconds: milliseconds));

  group('AppleSoundHands', skip: !isApple, () {
    SoundHandsContract.run(
      () => SoundHandsHarness(
        hands: AppleSoundHands(),
        events: {
          SoundSystemEvent.outputGone,
          if (isIOS) ...{
            SoundSystemEvent.interruption,
            SoundSystemEvent.servicesReset,
            SoundSystemEvent.anotherApp,
          },
        },
        begin: post,
        end: (event) => post(event, began: false),
        // macOS has no session that could refuse.
        refuseNext: isIOS ? () => probe.invokeMethod<void>('refuseNext') : null,
        output: () async => SoundTestOutput(
          id: (await probe.invokeMethod<int>('output'))!,
          isPaused: () async =>
              (await probe.invokeMethod<bool>('outputPaused'))!,
        ),
      ),
    );

    test('an armed output pauses while the main thread stands still', () async {
      final hands = AppleSoundHands();
      addTearDown(hands.dispose);
      final id = (await probe.invokeMethod<int>('output'))!;
      expect(await probe.invokeMethod<int>('stalledTrip'), isNull);
      await hands.arm({
        SoundSystemEvent.outputGone: {id},
      });
      final trips = [
        for (var i = 0; i < 20; i++)
          (await probe.invokeMethod<int>('stalledTrip'))!,
      ]..sort();
      debugPrint(
        'SOUND armed, main thread blocked for 300 ms: paused after '
        '${trips[10]} us, at worst ${trips.last} us',
      );
      expect(trips.last, lessThan(20000));

      final calls = <int>[];
      for (var i = 0; i < 200; i++) {
        final watch = Stopwatch()..start();
        await hands.arm({
          for (final event in SoundSystemEvent.values) event: {id},
        });
        calls.add(watch.elapsedMicroseconds);
      }
      calls.sort();
      debugPrint('SOUND arming: ${calls[100]} us, p95 ${calls[190]} us');
    });
  });

  group('AndroidSoundHands', skip: !isAndroid, () {
    // The system tells of the focus in its own time.
    Future<void> happen(SoundSystemEvent event, {bool began = true}) async {
      await post(event, began: began);
      await sleep(200);
    }

    // Only the system can tell of a pulled headset, and nothing here can have
    // it refuse the focus.
    SoundHandsContract.run(
      () => SoundHandsHarness(
        hands: AndroidSoundHands(),
        events: const {
          SoundSystemEvent.lostForGood,
          SoundSystemEvent.lostBriefly,
          SoundSystemEvent.duckRequest,
        },
        armedEvent: SoundSystemEvent.lostBriefly,
        begin: happen,
        end: (event) => happen(event, began: false),
        output: () async => SoundTestOutput(
          id: (await probe.invokeMethod<int>('output'))!,
          isPaused: () async =>
              (await probe.invokeMethod<bool>('outputPaused'))!,
        ),
        dispose: () async {
          for (final event in const [
            SoundSystemEvent.lostForGood,
            SoundSystemEvent.lostBriefly,
            SoundSystemEvent.duckRequest,
          ]) {
            await post(event, began: false);
          }
        },
      ),
    );

    test('they are the hands of the platform', () async {
      final hands = PlatformSoundHands.forPlatform();
      expect(hands, isA<AndroidSoundHands>());
      await hands!.dispose();
    });

    test('an armed output pauses while the main thread stands still', () async {
      final hands = AndroidSoundHands();
      addTearDown(hands.dispose);
      final id = (await probe.invokeMethod<int>('output'))!;
      await hands.apply(
        const SoundDecision.hold(
          kinds: [SoundKind.music],
          stance: SoundStance.take,
        ),
      );
      expect(await probe.invokeMethod<int>('stalledTrip'), isNull);
      await hands.arm({
        SoundSystemEvent.lostBriefly: {id},
      });
      final trips = [
        for (var i = 0; i < 20; i++)
          (await probe.invokeMethod<int>('stalledTrip'))!,
      ]..sort();
      debugPrint(
        'SOUND armed, main thread blocked for 300 ms: paused after '
        '${trips[10]} us, at worst ${trips.last} us',
      );
      expect(trips.last, lessThan(100000));
    });

    test('a voice at the ear is a conversation in the earpiece', () async {
      final arbiter = PolicySoundArbiter(
        policy: SoundPolicies.android,
        hands: AndroidSoundHands(),
      );
      addTearDown(arbiter.dispose);
      await probe.invokeMethod<int>('output');
      final voice = arbiter.file(
        const SoundClaim(
          SoundKind.voiceMessage,
          output: SoundOutput.earpiece(),
        ),
      );
      await sleep(500);
      expect(voice.verdict, const SoundVerdict.goOn());
      expect(
        await probe.invokeMethod<String>('outputUsage'),
        'voiceCommunication',
      );
      // Null before Android 12, which has no such device.
      final device = await probe.invokeMethod<int>('talksThrough');
      const earpiece = 1;
      expect(device, anyOf(isNull, earpiece));
      voice.dispose();
      await sleep(500);
      expect(await probe.invokeMethod<String>('outputUsage'), 'media');
    });
  });

  group('the arbiter over the session', skip: !isIOS, () {
    late PolicySoundArbiter arbiter;

    setUp(() async {
      arbiter = PolicySoundArbiter(
        policy: SoundPolicies.ios,
        hands: AppleSoundHands(),
      );
      await sleep(300);
    });
    tearDown(() async {
      await arbiter.dispose();
      await sleep(100);
    });

    Future<SoundHandle> file(SoundKind kind, {SoundOutput? output}) async {
      final settled = Completer<void>();
      final handle = arbiter.file(
        SoundClaim(kind, output: output ?? const SoundOutput.system()),
        onVerdict: (_) {
          if (!settled.isCompleted) settled.complete();
        },
      );
      if (handle.verdict is SoundVerdict$Wait) await settled.future;
      return handle;
    }

    test('V-06, B-47: rests in ambient, 1 s after a player', () async {
      expect(await category(), 'Ambient');
      final music = await file(SoundKind.music);
      expect(music.verdict, const SoundVerdict.goOn());
      expect(await category(), 'Playback');
      music.dispose();
      await sleep(600);
      expect(await category(), 'Playback');
      await sleep(900);
      expect(await category(), 'Ambient');
    });

    test('V-20: the earpiece is a category', () async {
      final voice = await file(
        SoundKind.voiceMessage,
        output: const SoundOutput.earpiece(),
      );
      expect(voice.verdict, const SoundVerdict.goOn());
      expect(await category(), 'PlayAndRecord');
    });

    test('a failed activation is a typed refusal', () async {
      await probe.invokeMethod<void>('refuseNext');
      final music = await file(SoundKind.music);
      expect(
        music.verdict,
        const SoundVerdict.refused(SoundRefusal.activationFailed),
      );
    });

    test('B-52: a reset sets everything again and is told', () async {
      var resets = 0;
      arbiter.addResetListener(() => resets++);
      final music = await file(SoundKind.music);
      await probe.invokeMethod<void>('loseSession');
      expect(await category(), 'SoloAmbient');
      await post(SoundSystemEvent.servicesReset);
      await sleep(1500);
      expect(await category(), 'Playback');
      expect(resets, 1);
      music.dispose();
    });

    test('an interruption without a way back leaves music paused', () async {
      final music = await file(SoundKind.music);
      await post(SoundSystemEvent.interruption);
      await sleep(50);
      expect(music.verdict, isA<SoundVerdict$Pause>());
      music.answer(SoundAnswer.done);
      await post(SoundSystemEvent.interruption, began: false, resumes: false);
      await sleep(50);
      expect(music.verdict, isA<SoundVerdict$Pause>());
      music.dispose();
      final again = await file(SoundKind.music);
      expect(again.verdict, const SoundVerdict.goOn());
    });

    test('a capture session leaves the session alone', () async {
      expect((await session())['captureSetsIt'], isFalse);
      await arbiter.dispose();
      expect((await session())['captureSetsIt'], isTrue);
    });

    test('a video of the pool has the session, and gives it back', () async {
      await arbiter.dispose();
      final media = await LocalMedia.start();
      final sound = VideoSound.arbiter();
      final pool = PlayerPool(backend: media.backend, arbiter: sound);
      addTearDown(() async {
        pool.dispose();
        await sound.dispose();
        await media.close();
      });
      await sleep(300);
      expect(await category(), 'Ambient');
      // Loud enough to be heard by the arbiter alone.
      final lease = pool.lease(LocalMedia.clip)
        ..setVolume(0.001)
        ..play();
      await until(() => lease.position > const Duration(milliseconds: 300));
      expect(await category(), 'Playback');
      expect((await session())['mode'], 'AVAudioSessionModeMoviePlayback');

      await post(SoundSystemEvent.interruption);
      await until(() => !lease.state.value.playing);
      expect(pool.soundOwner, LocalMedia.clip);
      await post(SoundSystemEvent.interruption, began: false);
      await until(() => lease.state.value.playing);
      final at = lease.position;
      await until(() => lease.position > at);

      lease.pause();
      expect(pool.soundOwner, isNull);
      await sleep(1500);
      expect(await category(), 'Ambient');
    });
  });

  test(
    "after the sound service was lost the system's player is another, and "
    'goes on',
    () async {
      final media = await LocalMedia.start();
      final pool = PlayerPool(backend: media.backend);
      addTearDown(() async {
        pool.dispose();
        await media.close();
      });
      final lease = pool.lease(LocalMedia.clip)
        ..setVolume(0.001)
        ..play();
      await until(() => lease.position > const Duration(seconds: 1));
      final texture = lease.state.value.textureId;
      expect(texture, isNotNull);
      await post(SoundSystemEvent.servicesReset);
      await until(
        () => switch (lease.state.value) {
          PlayerState(:final textureId?, playing: true) => textureId != texture,
          _ => false,
        },
      );
      final at = lease.position;
      expect(at, greaterThan(const Duration(seconds: 1)));
      await until(
        () => lease.position > at + const Duration(milliseconds: 500),
      );
    },
    skip: !isIOS,
  );

  group('a player armed ahead', skip: !isApple && !isAndroid, () {
    final event = isAndroid
        ? SoundSystemEvent.lostBriefly
        : SoundSystemEvent.outputGone;

    test('stops while the main thread stands still, and is not paused by its '
        'user', () async {
      final media = await LocalMedia.start();
      final hands = VideoSound.hands() as SoundReflexHands;
      final engine = media.backend.create(LocalMedia.clip)
        ..setVolume(0.001)
        ..prepare();
      addTearDown(() async {
        engine.dispose();
        await hands.dispose();
        await media.close();
      });
      await hands.apply(
        const SoundDecision.hold(
          kinds: [SoundKind.videoSound],
          stance: SoundStance.take,
        ),
      );
      // How far it plays from an event that comes with a main thread blocked for
      // 800 ms, until the host's word can reach it.
      Future<int> playsOn() async {
        engine.seekTo(Duration.zero);
        engine.play();
        await until(() => engine.position > const Duration(milliseconds: 300));
        final from = engine.position;
        await post(event, stall: 800);
        await sleep(100);
        return (engine.position - from).inMilliseconds;
      }

      final unarmed = await playsOn();
      await post(event, began: false);
      await hands.arm({
        event: {engine.soundOutput!},
      });
      final paused = hands.signals
          .where((signal) => signal is SoundSignal$Began)
          .first;
      final armed = await playsOn();
      debugPrint(
        'SOUND a video plays on: armed $armed ms, unarmed $unarmed ms',
      );
      expect(unarmed, greaterThan(700));
      expect(armed, lessThan(400));
      expect(
        await paused,
        SoundSignal.began(event, paused: {engine.soundOutput!}),
      );
      await sleep(300);
      final stoodAt = engine.position;
      await sleep(300);
      expect(engine.position, stoodAt);
      expect(engine.state.value.playing, isTrue);

      // The word that it goes on.
      engine.play();
      await until(() => engine.position > stoodAt);
    });
  });
}

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:http_bytes_cache/native_reader.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/native.dart';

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
  }) => probe.invokeMethod('post', {
    'event': event.name,
    'began': began,
    'resumes': resumes,
  });

  Future<Map<String, Object?>> session() async =>
      (await probe.invokeMapMethod<String, Object?>('session'))!;

  Future<String> category() async => '${(await session())['category']}'
      .replaceFirst('AVAudioSessionCategory', '');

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

    test('the pool takes turns with the hand', () async {
      final directory = Directory.systemTemp.createTempSync('sound_hands');
      final store = await BytesCache.open(directory: directory.path);
      final backend = NativePlayerBackend(
        readers: NativeRangedReaders(
          RangedBytes(store: store, client: HttpBytesClient()),
        ),
        sourcesOf: (_) => const [],
      );
      addTearDown(() async {
        await store.close();
        directory.deleteSync(recursive: true);
      });
      final focus = backend.audioFocus;
      // Nothing holds: as ever, then the arbiter's rest.
      focus.request();
      await sleep(300);
      expect(await category(), 'Playback');
      expect((await session())['mode'], 'AVAudioSessionModeMoviePlayback');
      focus.abandon();
      await sleep(300);
      expect(await category(), 'Ambient');

      final recording = await file(SoundKind.voiceRecording);
      expect(recording.verdict, const SoundVerdict.goOn());
      focus.request();
      await sleep(300);
      expect(await category(), 'PlayAndRecord');
      recording.dispose();
      await sleep(300);
      // The pool still sounds, so the rest waits for it.
      expect(await category(), 'PlayAndRecord');
      focus.abandon();
      await sleep(300);
      expect(await category(), 'Ambient');
    });
  });
}

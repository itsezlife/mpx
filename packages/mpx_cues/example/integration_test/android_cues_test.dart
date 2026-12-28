import 'dart:developer';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_cues/mpx_cues.dart';
import 'package:mpx_cues/testing.dart';
import 'package:mpx_cues_example/sound_onsets.dart';

const _tick = SampleSource.asset('assets/tick.wav');
const _none = SampleSource.asset('assets/none.wav');
const _channel = MethodChannel('dev.mpx.cues_probe');

/// The samples and haptics of Android on the system's own pool, players and
/// motor, under the arbiter. The haptics are felt: every kind on every tier.
///
/// Nothing is heard unless run with `--dart-define=ALOUD=true`. Then the phone's
/// microphone hears its loudspeaker: lay it down in a quiet room, with the
/// ringer on, no Do Not Disturb, no headset and the volumes well up, and allow
/// the microphone when asked.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const isAloud = bool.fromEnvironment('ALOUD');
  final isAndroid = defaultTargetPlatform == TargetPlatform.android;
  late Directory directory;
  late SampleSource bell;
  late SampleSource long;

  setUpAll(() async {
    directory = Directory.systemTemp.createTempSync('mpx_cues_');
    final asset = await rootBundle.load('assets/tick.wav');
    SampleSource write(String name, Uint8List file) {
      final path = '${directory.path}/$name';
      File(path).writeAsBytesSync(file);
      return SampleSource.file(path);
    }

    bell = write('bell.wav', Uint8List.sublistView(asset));
    long = write('long.wav', _TwoTicks.file());
  });
  tearDownAll(() => directory.deleteSync(recursive: true));

  Future<void> sleep(int milliseconds) =>
      Future.delayed(Duration(milliseconds: milliseconds));

  PolicySoundArbiter openArbiter() => PolicySoundArbiter(
    policy: SoundPolicies.android,
    hands: AndroidSoundHands(),
  );

  // The ringer of the phone is not this test's to set.
  PolicySamplePlayer openPlayer(SoundArbiter arbiter) => PolicySamplePlayer(
    arbiter: arbiter,
    hands: PlatformSampleHands.forPlatform()!,
    policy: const SamplePolicy(voices: 4),
  );

  group('Android', skip: !isAndroid, () {
    SampleHandsContract.run(
      () => SampleHandsHarness(
        hands: PlatformSampleHands.forPlatform()!,
        asset: _tick,
        file: bell,
        broken: _none,
      ),
    );

    SamplePlayerContract.run(() {
      final arbiter = openArbiter();
      final player = openPlayer(arbiter);
      return SamplePlayerHarness(
        player: player,
        asset: _tick,
        file: bell,
        broken: _none,
        dispose: () async {
          await player.dispose();
          await arbiter.dispose();
        },
      );
    });

    for (final tier in AndroidHapticTier.values) {
      group('no better than ${tier.name}', () {
        HapticPlayerContract.run(() => AndroidHapticPlayer(highest: tier));
      });
    }

    test('the ringer is what the system says it is set to', () async {
      final ringer = AndroidDeviceRinger();
      addTearDown(ringer.dispose);
      await sleep(200);
      final numbers = await _channel.invokeListMethod<int>('ringer');
      final [mode, filter] = numbers!;
      debugPrint(
        'CUES ringer: ${ringer.mode.name}, quiet: ${ringer.isQuiet} ($numbers)',
      );
      // Neither is this test's to set: it can tell no more than how they are.
      expect(ringer.mode, switch (mode) {
        0 => RingerMode.silent,
        1 => RingerMode.vibrate,
        _ => RingerMode.normal,
      });
      // Unknown and "all" let every sound through.
      expect(ringer.isQuiet, filter > 1);
    });

    group('under the arbiter', () {
      late PolicySoundArbiter arbiter;
      late PolicySamplePlayer player;

      setUp(() async {
        arbiter = openArbiter();
        player = openPlayer(arbiter);
        await player.load(_tick);
        await player.load(long);
        expect(player.isLoaded(long), isTrue);
      });
      tearDown(() async {
        await player.dispose();
        await arbiter.dispose();
        await sleep(100);
      });

      test('each use follows its own volume', () async {
        for (final use in SampleUse.values) {
          // Too low to hear, but not 0: Android 16 takes a player whose own
          // volume is 0 off its list of what plays.
          final playback = player.play(long, volume: 0.001, use: use);
          await sleep(300);
          final playing = await _channel
              .invokeListMethod<Map<Object?, Object?>>('playing');
          debugPrint('CUES ${use.name}: $playing');
          if (playing != null) {
            expect(
              playing.map((sound) => sound['usage']),
              contains(const AndroidSampleSetup().usageOf(use).value),
            );
          }
          playback.stop();
          await playback.ended;
          await sleep(100);
        }
      });

      test('a recording silences a sample, a call only a notice', () async {
        final recording = arbiter.file(
          const SoundClaim(SoundKind.voiceRecording),
        );
        await sleep(200);
        expect(await player.play(_tick, volume: 0).ended, SampleEnd.silent);
        recording.dispose();
        final call = arbiter.file(const SoundClaim(SoundKind.call));
        await sleep(200);
        expect(await player.play(_tick, volume: 0).ended, SampleEnd.finished);
        final notice = player.play(
          _tick,
          volume: 0,
          use: SampleUse.notification,
        );
        expect(await notice.ended, SampleEnd.silent);
        call.dispose();
      });

      group('aloud', skip: isAloud ? null : 'run with ALOUD=true', () {
        final ear = _Ear();

        setUpAll(() async {
          expect(await _channel.invokeMethod<bool>('mayListen'), isTrue);
        });

        for (final use in SampleUse.values) {
          test('how long from the call to the sound: ${use.name}', () async {
            final asked = <int>[];
            final heard = await ear.during(() async {
              for (var i = 0; i < 40; i++) {
                asked.add(Timeline.now);
                await player.play(_tick, use: use).ended;
                await sleep(300);
              }
            });
            final latencies = [
              for (final at in asked)
                if (heard.where((onset) => onset >= at).firstOrNull
                    case final onset? when onset - at < 300000)
                  Duration(microseconds: onset - at),
            ];
            // The way through the microphone is in it.
            debugPrint('CUES ${SoundFigure(use.name, latencies)}');
            expect(latencies, hasLength(40));
          });
        }

        test('the same sample twice 60 ms apart is two plays', () async {
          final heard = await ear.during(() async {
            player.play(_tick);
            await sleep(60);
            await player.play(_tick).ended;
            await sleep(300);
          });
          debugPrint('CUES 60 ms apart: $heard');
          expect(heard, hasLength(2));
          expect(heard[1] - heard[0], closeTo(60000, 25000));
        });

        test('a sample too long for the pool is heard to its end', () async {
          final heard = await ear.during(() async {
            await player.play(long, use: SampleUse.notification).ended;
            await sleep(300);
          });
          debugPrint('CUES long: $heard');
          expect(heard, hasLength(2));
          expect(heard[1] - heard[0], closeTo(_TwoTicks.apart * 1000, 25000));
        });
      });
    });
  });
}

/// The phone's microphone.
final class _Ear {
  /// When each sound heard while [work] ran began, on the clock of
  /// [Timeline.now].
  Future<List<int>> during(Future<void> Function() work) async {
    final before = Timeline.now;
    final native = (await _channel.invokeMethod<int>('now'))!;
    final ahead = native - (before + Timeline.now) ~/ 2;
    final listening = _channel.invokeMapMethod<String, Object?>(
      'listen',
      60000,
    );
    await Future<void>.delayed(const Duration(milliseconds: 700));
    await work();
    await _channel.invokeMethod<void>('leave');
    final answer = (await listening)!;
    final rate = answer['rate']! as int;
    final began = answer['began']! as int;
    final bytes = Uint8List.fromList(answer['frames']! as Uint8List);
    return [
      for (final onset in SoundOnsets(
        rate: rate,
      ).find(Int16List.sublistView(bytes)))
        began + onset * 1000000 ~/ rate - ahead,
    ];
  }
}

/// A file of seven seconds, 1.3 MB decoded, with a tick at its start and one
/// near its end.
abstract final class _TwoTicks {
  /// How far apart, in milliseconds.
  static const int apart = 6500;

  static Uint8List file() {
    const rate = 48000;
    const frames = 7 * rate;
    final file = ByteData(44 + frames * 4);
    void text(int at, String text) {
      for (final (i, unit) in text.codeUnits.indexed) {
        file.setUint8(at + i, unit);
      }
    }

    text(0, 'RIFF');
    file.setUint32(4, 36 + frames * 4, Endian.little);
    text(8, 'WAVEfmt ');
    file
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little)
      ..setUint16(22, 2, Endian.little)
      ..setUint32(24, rate, Endian.little)
      ..setUint32(28, rate * 4, Endian.little)
      ..setUint16(32, 4, Endian.little)
      ..setUint16(34, 16, Endian.little);
    text(36, 'data');
    file.setUint32(40, frames * 4, Endian.little);
    for (final start in [0, apart * rate ~/ 1000]) {
      for (var i = 0; i < rate ~/ 10; i++) {
        final value = (math.sin(i / 4) * 9000 * math.exp(-i / 800)).round();
        file
          ..setInt16(44 + (start + i) * 4, value, Endian.little)
          ..setInt16(46 + (start + i) * 4, value, Endian.little);
      }
    }
    return file.buffer.asUint8List();
  }
}

import 'dart:async';
import 'dart:developer';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_cues/mpx_cues.dart';
import 'package:mpx_cues/testing.dart';

const _tick = SampleSource.asset('assets/tick.wav');
const _none = SampleSource.asset('assets/none.wav');

/// The samples and haptics of iOS and macOS on the system's own players and,
/// on iOS, in the app's real audio session under the arbiter. At volume 0:
/// nothing is heard. The events are made up, posted as the system posts them.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('dev.mpx.cues_probe');
  final isIOS = defaultTargetPlatform == TargetPlatform.iOS;
  late Directory directory;
  late SampleSource bell;

  setUpAll(() async {
    directory = Directory.systemTemp.createTempSync('mpx_cues_');
    final file = File('${directory.path}/bell.wav');
    final asset = await rootBundle.load('assets/tick.wav');
    file.writeAsBytesSync(Uint8List.sublistView(asset));
    bell = SampleSource.file(file.path);
  });
  tearDownAll(() => directory.deleteSync(recursive: true));

  Future<Map<String, Object?>> session() async =>
      (await channel.invokeMapMethod<String, Object?>('session'))!;

  Future<String> category() async => '${(await session())['category']}'
      .replaceFirst('AVAudioSessionCategory', '');

  Future<void> sleep(int milliseconds) =>
      Future.delayed(Duration(milliseconds: milliseconds));

  PolicySoundArbiter openArbiter() =>
      PolicySoundArbiter(policy: SoundPolicies.ios, hands: AppleSoundHands());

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
    final player = PolicySamplePlayer(
      arbiter: arbiter,
      hands: PlatformSampleHands.forPlatform()!,
      policy: SamplePolicies.ios,
    );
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

  HapticPlayerContract.run(() => PlatformHapticPlayer.forPlatform()!);

  group('under the arbiter', () {
    late PolicySoundArbiter arbiter;
    late PolicySamplePlayer player;

    setUp(() async {
      arbiter = openArbiter();
      await sleep(200);
      player = PolicySamplePlayer(
        arbiter: arbiter,
        hands: PlatformSampleHands.forPlatform()!,
        policy: SamplePolicies.ios,
      );
      await player.load(_tick);
    });
    tearDown(() async {
      await player.dispose();
      await arbiter.dispose();
      await sleep(100);
    });

    test('two plays at once are both heard to their end', () async {
      final first = player.play(_tick, volume: 0);
      final second = player.play(_tick, volume: 0);
      expect(
        await Future.wait([first.ended, second.ended]),
        everyElement(SampleEnd.finished),
      );
    });

    test('how long from the call to the first frame', () async {
      final probe = SoundProbe(channel: channel);
      await probe.compareClocks();
      Future<void> measure(String name) async {
        final values = <Duration>[];
        for (var i = 0; i < 40; i++) {
          final askedAt = Timeline.now;
          final sample = player.play(_tick, volume: 0);
          values.add(await probe.sample(askedAt: askedAt));
          expect(await sample.ended, SampleEnd.finished);
          await sleep(50);
        }
        debugPrint('CUES ${SoundFigure(name, values)}');
      }

      await measure('at rest');
      final music = arbiter.file(const SoundClaim(SoundKind.music));
      await sleep(300);
      await measure('beside music');
      music.dispose();
    });

    test(
      'V-06: at rest a sample sounds in ambient and changes nothing',
      skip: !isIOS,
      () async {
        expect(await category(), 'Ambient');
        final sample = player.play(_tick, volume: 0);
        await sleep(30);
        expect(await category(), 'Ambient');
        expect(await sample.ended, SampleEnd.finished);
        expect(await category(), 'Ambient');
      },
    );

    test(
      'a sample that sounds as the arbiter rests is over, and the next '
      'one sounds',
      skip: !isIOS,
      () async {
        final music = arbiter.file(const SoundClaim(SoundKind.music));
        await sleep(300);
        expect(await category(), 'Playback');
        music.dispose();
        final rests = Stopwatch()..start();
        // Whatever sounds around the rest ends.
        while (rests.elapsedMilliseconds < 1500) {
          final end = await player.play(_tick, volume: 0).ended;
          expect(end, SampleEnd.finished);
        }
        expect(await category(), 'Ambient');
        expect(await player.play(_tick, volume: 0).ended, SampleEnd.finished);
      },
    );

    test(
      'B-52: a sample sounds after the sound service was lost, and what '
      'sounded is over',
      skip: !isIOS,
      () async {
        final cut = player.play(_tick, volume: 0);
        await sleep(20);
        final told = Completer<void>();
        arbiter.addResetListener(told.complete);
        await channel.invokeMethod<void>('loseServices');
        await cut.ended.timeout(const Duration(seconds: 1));
        await told.future.timeout(const Duration(seconds: 3));
        expect(await category(), 'Ambient');
        await player.load(_tick);
        expect(await player.play(_tick, volume: 0).ended, SampleEnd.finished);
      },
    );

    test('an interruption ends what sounds', skip: !isIOS, () async {
      final cut = player.play(_tick, volume: 0);
      await sleep(10);
      final watch = Stopwatch()..start();
      await channel.invokeMethod<void>('interrupt');
      await cut.ended;
      expect(watch.elapsedMilliseconds, lessThan(60));
    });
  });
}

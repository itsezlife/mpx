import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_cues/mpx_cues.dart';
import 'package:mpx_cues/testing.dart';

import '../support/fake_android_side.dart';
import '../support/test_samples.dart';

const _tick = SampleSource.asset('tick.wav');
const _text = SampleSource.asset('text.wav');

/// Where each use is heard: the system's numbers for a usage, which name the
/// volume and the rules it follows.
const _usages = {
  SampleUse.feedback: 13, // The interface: the system's volume.
  SampleUse.notification: 5, // A notification.
  SampleUse.askedFor: 4, // An alarm, which the ringer does not silence.
};

/// What a short sample does while something holds the sound (V-46, R3; rows
/// A-22 and A-23): a tick beside playback and a call, never into a recording;
/// a notice in neither.
const _holding = <SoundKind, ({bool tick, bool notice})>{
  SoundKind.videoSound: (tick: true, notice: true),
  SoundKind.voiceMessage: (tick: true, notice: true),
  SoundKind.roundMessage: (tick: true, notice: true),
  SoundKind.music: (tick: true, notice: true),
  SoundKind.recordedPreview: (tick: true, notice: true),
  SoundKind.voiceRecording: (tick: false, notice: false),
  SoundKind.roundRecording: (tick: false, notice: false),
  SoundKind.call: (tick: true, notice: false),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeAndroidSide side;
  late Directory directory;
  late SampleSource bell;

  setUp(() {
    side = FakeAndroidSide();
    directory = Directory.systemTemp.createTempSync('mpx_cues_');
    final file = File('${directory.path}/bell.wav')
      ..writeAsBytesSync(TestSamples.wav());
    bell = SampleSource.file(file.path);
  });
  tearDown(() {
    side.dispose();
    directory.deleteSync(recursive: true);
  });

  SampleHands open({AndroidSampleSetup setup = const AndroidSampleSetup()}) =>
      DecodedSampleHands(
        SampleOutput.pooled(setup: setup),
        ringer: AndroidDeviceRinger(),
        assets: TestAssets({
          'tick.wav': TestSamples.wav(),
          'text.wav': TestSamples.text,
        }),
      );

  Future<void> finish() async {
    await pumpEventQueue();
    side.finish();
  }

  SampleOutputContract.run(
    () => SampleOutputHarness(
      output: SampleOutput.pooled(),
      sound: TestSamples.wav(),
      broken: TestSamples.text,
      finish: finish,
    ),
  );

  SampleHandsContract.run(
    () => SampleHandsHarness(
      hands: open(),
      asset: _tick,
      file: bell,
      broken: _text,
      finish: finish,
    ),
  );

  SamplePlayerContract.run(() {
    final player = PolicySamplePlayer(
      arbiter: FakeSoundArbiter(),
      hands: open(),
      policy: SamplePolicies.android,
    );
    return SamplePlayerHarness(
      player: player,
      asset: _tick,
      file: bell,
      broken: _text,
      finish: finish,
      dispose: player.dispose,
    );
  });

  test('V-46: a file crosses once, with the pool it goes into', () async {
    final hands = open();
    await hands.load(_tick);
    hands
      ..play(_tick, volume: 0.25)
      ..play(_tick, volume: 1);
    await pumpEventQueue();
    final opened = side.argumentsOf('open').single! as Map;
    expect(opened..remove('file'), {
      'pooledAs': 13,
      'preparedAs': 5,
      'streams': 5,
      'largestPooled': 1048576,
    });
    expect(
      [for (final play in side.argumentsOf('play')) (play! as Map)['volume']],
      [0.25, 1],
    );
    expect(side.sounding, hasLength(2));
    await hands.dispose();
  });

  Future<List<Object?>> usagesOf(AndroidSampleSetup setup) async {
    final hands = open(setup: setup);
    await hands.load(_tick);
    for (final use in SampleUse.values) {
      hands.play(_tick, volume: 0, use: use);
    }
    await pumpEventQueue();
    await hands.dispose();
    return [
      for (final play in side.argumentsOf('play')) (play! as Map)['usage'],
    ];
  }

  test('each use follows its own volume (N-12, S-10)', () async {
    expect(await usagesOf(const AndroidSampleSetup()), [
      for (final use in SampleUse.values) _usages[use],
    ]);
  });

  test('a host has a use follow another volume, one unnamed here too, and '
      'sets the limits of the pool', () async {
    const setup = AndroidSampleSetup(
      feedback: AndroidSampleUsage.media,
      askedFor: AndroidSampleUsage(14),
      streams: 2,
      largestPooled: 1000,
    );
    expect(await usagesOf(setup), [1, 5, 14]);
    final opened = side.argumentsOf('open').single! as Map;
    expect(opened['pooledAs'], 1);
    expect(opened['streams'], 2);
    expect(opened['largestPooled'], 1000);
  });

  group('the ringer', () {
    test('is what the device says, from the start and as it turns', () async {
      side.ringer = {'mode': 'vibrate', 'quiet': true};
      final hands = open();
      await pumpEventQueue();
      expect((hands.ringer, hands.isQuiet), (RingerMode.vibrate, true));
      await side.turn('silent');
      expect((hands.ringer, hands.isQuiet), (RingerMode.silent, false));
      await side.turn('normal');
      expect((hands.ringer, hands.isQuiet), (RingerMode.normal, false));
      await hands.dispose();
    });

    test('is known once a sample is loaded', () async {
      side.ringer = {'mode': 'silent', 'quiet': false};
      final hands = open();
      await hands.load(_tick);
      expect(hands.ringer, RingerMode.silent);
      await hands.dispose();
    });

    test('is told to all, and is no longer watched for nobody', () async {
      final first = AndroidDeviceRinger();
      final second = AndroidDeviceRinger();
      await pumpEventQueue();
      await side.turn('vibrate');
      expect([first.mode, second.mode], everyElement(RingerMode.vibrate));
      first
        ..dispose()
        ..dispose();
      expect(side.argumentsOf('leaveRinger'), isEmpty);
      await side.turn('silent');
      expect(first.mode, RingerMode.vibrate);
      expect(second.mode, RingerMode.silent);
      second.dispose();
      await pumpEventQueue();
      expect(side.argumentsOf('leaveRinger'), hasLength(1));
    });

    test('a word it does not know rings', () async {
      side.ringer = {'mode': 'purring', 'quiet': false};
      final ringer = AndroidDeviceRinger();
      await pumpEventQueue();
      expect(ringer.mode, RingerMode.normal);
      ringer.dispose();
    });
  });

  test('what the ringer silences is a value of the policy', () async {
    side.ringer = {'mode': 'vibrate', 'quiet': false};
    Future<List<SampleEnd>> endsUnder(SamplePolicy policy) async {
      final player = PolicySamplePlayer(
        arbiter: FakeSoundArbiter(),
        hands: open(),
        policy: policy,
      );
      await player.load(_tick);
      final plays = [
        for (final use in SampleUse.values) player.play(_tick, use: use),
      ];
      await finish();
      final ends = [for (final play in plays) await play.ended];
      await player.dispose();
      return ends;
    }

    const heard = SampleEnd.finished;
    const silent = SampleEnd.silent;
    expect(await endsUnder(SamplePolicies.android), [silent, silent, heard]);
    // S-04: silent with the ringer off alone.
    const silentOnly = SamplePolicy(silentRingers: {RingerMode.silent});
    expect(await endsUnder(silentOnly), everyElement(heard));
  });

  for (final MapEntry(key: kind, value: cell) in _holding.entries) {
    test('V-46, R3: a sample while ${kind.name} holds', () async {
      final arbiter = PolicySoundArbiter(
        policy: SoundPolicies.android,
        hands: FakeSoundHands(),
      );
      final player = PolicySamplePlayer(
        arbiter: arbiter,
        hands: open(),
        policy: SamplePolicies.android,
      );
      await player.load(_tick);
      final holder = arbiter.file(SoundClaim(kind));
      await pumpEventQueue();
      final tick = player.play(_tick);
      final notice = player.play(_tick, use: SampleUse.notification);
      expect(holder.verdict, const SoundVerdict.goOn());
      await finish();
      SampleEnd end({required bool sounds}) =>
          sounds ? SampleEnd.finished : SampleEnd.silent;
      expect(await tick.ended, end(sounds: cell.tick));
      expect(await notice.ended, end(sounds: cell.notice));
      holder.dispose();
      await player.dispose();
      await arbiter.dispose();
    });
  }

  test('an app without the native side is silent and nothing more', () async {
    side.dispose();
    final hands = open();
    expect(await hands.load(_tick), isFalse);
    expect(hands.ringer, RingerMode.normal);
    await hands.dispose();
  });

  test('Android has hands of its own, under its ringer', () async {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    side.ringer = {'mode': 'vibrate', 'quiet': false};
    final hands = PlatformSampleHands.forPlatform();
    expect(hands, isA<DecodedSampleHands<int>>());
    await pumpEventQueue();
    expect(hands!.ringer, RingerMode.vibrate);
    await hands.dispose();
  });
}

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_cues/mpx_cues.dart';
import 'package:mpx_cues/testing.dart';

import '../support/fake_apple_side.dart';
import '../support/test_samples.dart';

const _tick = SampleSource.asset('tick.wav');
const _text = SampleSource.asset('text.wav');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeAppleSide side;
  late Directory directory;
  late SampleSource bell;

  setUp(() {
    side = FakeAppleSide();
    directory = Directory.systemTemp.createTempSync('mpx_cues_');
    final file = File('${directory.path}/bell.wav')
      ..writeAsBytesSync(TestSamples.wav());
    bell = SampleSource.file(file.path);
  });
  tearDown(() {
    side.dispose();
    directory.deleteSync(recursive: true);
  });

  SampleHands open() => DecodedSampleHands(
    SampleOutput.prepared(),
    assets: TestAssets({
      'tick.wav': TestSamples.wav(),
      'text.wav': TestSamples.text,
    }),
  );

  SampleOutputContract.run(
    () => SampleOutputHarness(
      output: SampleOutput.prepared(),
      sound: TestSamples.wav(),
      broken: TestSamples.text,
      finish: () async {
        await pumpEventQueue();
        side.finish();
      },
    ),
  );

  SampleHandsContract.run(
    () => SampleHandsHarness(
      hands: open(),
      asset: _tick,
      file: bell,
      broken: _text,
      finish: () async {
        await pumpEventQueue();
        side.finish();
      },
    ),
  );

  SamplePlayerContract.run(() {
    final player = PolicySamplePlayer(
      arbiter: FakeSoundArbiter(),
      hands: open(),
      policy: SamplePolicies.ios,
    );
    return SamplePlayerHarness(
      player: player,
      asset: _tick,
      file: bell,
      broken: _text,
      finish: () async {
        await pumpEventQueue();
        side.finish();
      },
      dispose: player.dispose,
    );
  });

  test('a file crosses to the platform once, a play brings its volume only '
      '(V-46)', () async {
    final hands = open();
    await hands.load(_tick);
    final voices = [
      hands.play(_tick, volume: 0.25),
      hands.play(_tick, volume: 1),
    ];
    await pumpEventQueue();
    expect(side.argumentsOf('open'), hasLength(1));
    expect(side.volumes, [0.25, 1]);
    expect(side.sounding, hasLength(2));
    voices.first.stop();
    await voices.first.ended;
    expect(side.sounding, hasLength(1));
    await hands.dispose();
  });

  test('what is unloaded, opened anew or disposed is closed on the '
      'platform', () async {
    final hands = open();
    await hands.load(_tick);
    await hands.load(_tick);
    await pumpEventQueue();
    expect(side.files.keys, [2]);
    hands.unload(_tick);
    await pumpEventQueue();
    expect(side.files, isEmpty);
    await hands.load(_tick);
    await hands.load(bell);
    await hands.dispose();
    await pumpEventQueue();
    expect(side.files, isEmpty);
  });

  test('a file unloaded or disposed while it is opened is closed', () async {
    final hands = open();
    final loading = hands.load(_tick);
    hands.unload(_tick);
    await loading;
    await pumpEventQueue();
    expect(side.files, isEmpty);
    final opens = Completer<void>();
    side.opens = opens.future;
    final late = hands.load(_tick);
    await pumpEventQueue();
    await hands.dispose();
    opens.complete();
    expect(await late, isFalse);
    await pumpEventQueue();
    expect(side.files, isEmpty);
  });

  test('every sample is opened anew after the sound service was lost '
      '(B-52)', () async {
    final arbiter = FakeSoundArbiter();
    final player = PolicySamplePlayer(
      arbiter: arbiter,
      hands: open(),
      policy: SamplePolicies.ios,
    );
    await player.load(_tick);
    arbiter.reset();
    await player.load(_tick);
    expect(side.argumentsOf('open'), hasLength(2));
    final sample = player.play(_tick);
    await pumpEventQueue();
    side.finish();
    expect(await sample.ended, SampleEnd.finished);
    await player.dispose();
  });

  test('an app without the native side is silent and nothing more', () async {
    side.dispose();
    final hands = open();
    expect(await hands.load(_tick), isFalse);
    await hands.dispose();
  });

  test('iOS and macOS have hands of their own; a layer comes first', () async {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    for (final platform in [TargetPlatform.iOS, TargetPlatform.macOS]) {
      debugDefaultTargetPlatformOverride = platform;
      final hands = PlatformSampleHands.forPlatform();
      expect(hands, isA<DecodedSampleHands<int>>());
      await hands!.dispose();
      final layer = FakeSoundDeviceLayer();
      final mixed = PlatformSampleHands.forPlatform(layer: layer);
      expect(mixed, isA<DecodedSampleHands<SoundSamples>>());
      await mixed!.dispose();
      await layer.dispose();
    }
  });
}

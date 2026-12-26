@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_cues/mpx_cues.dart';
import 'package:mpx_cues/testing.dart';

import '../support/test_samples.dart';

const _tick = SampleSource.asset('tick.wav');
const _long = SampleSource.asset('long.wav');
const _text = SampleSource.asset('text.wav');
const _voice = SampleSource.asset('voice.ogg');

void main() {
  late Directory directory;
  late SampleSource bell;
  late SampleSource none;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('mpx_cues_');
    final file = File('${directory.path}/bell.wav')
      ..writeAsBytesSync(TestSamples.wav());
    bell = SampleSource.file(file.path);
    none = SampleSource.file('${directory.path}/none.wav');
  });
  tearDown(() => directory.deleteSync(recursive: true));

  final assets = TestAssets({
    'tick.wav': TestSamples.wav(),
    'long.wav': TestSamples.wav(frames: 48000 * 60),
    'text.wav': TestSamples.text,
  });

  SampleHands handsOver(SoundDeviceLayer layer) =>
      DecodedSampleHands(SampleOutput.mixed(layer), assets: assets);

  final layers = <String, SoundDeviceLayer Function()>{
    'the fake layer': FakeSoundDeviceLayer.new,
    // On Windows and Linux always, on a Mac by this workspace's user define.
    'the native layer': () => SoundDeviceLayer.open(isSilent: true)!,
  };
  for (final MapEntry(key: name, value: open) in layers.entries) {
    group('over $name', () {
      SampleHandsContract.run(() {
        final layer = open();
        return SampleHandsHarness(
          hands: handsOver(layer),
          asset: _tick,
          file: bell,
          broken: none,
          dispose: layer.dispose,
        );
      });

      SampleOutputContract.run(() {
        final layer = open();
        return SampleOutputHarness(
          output: SampleOutput.mixed(layer),
          sound: TestSamples.wav(),
          broken: TestSamples.text,
          dispose: layer.dispose,
        );
      });

      SamplePlayerContract.run(() {
        final sound = DesktopSoundHands(open());
        final arbiter = PolicySoundArbiter(
          policy: SoundPolicies.desktop,
          hands: sound,
        );
        final player = PolicySamplePlayer(
          arbiter: arbiter,
          hands: handsOver(sound.layer),
          policy: SamplePolicies.desktop,
        );
        return SamplePlayerHarness(
          player: player,
          asset: _tick,
          file: bell,
          broken: none,
          dispose: () async {
            await player.dispose();
            await arbiter.dispose();
          },
        );
      });
    });
  }

  group("under the desktop's arbiter", () {
    late FakeSoundDeviceLayer layer;
    late PolicySoundArbiter arbiter;
    late PolicySamplePlayer player;

    setUp(() async {
      layer = FakeSoundDeviceLayer();
      arbiter = PolicySoundArbiter(
        policy: SoundPolicies.desktop,
        hands: DesktopSoundHands(layer),
      );
      player = PolicySamplePlayer(
        arbiter: arbiter,
        hands: handsOver(layer),
        policy: SamplePolicies.desktop,
      );
      await player.load(_tick);
      await player.load(_long);
    });
    tearDown(() async {
      await player.dispose();
      await arbiter.dispose();
    });

    test('a sample opens no second output beside music, and ducks it '
        '(V-46)', () async {
      final music = arbiter.file(const SoundClaim(SoundKind.music));
      await pumpEventQueue();
      expect(layer.openedOutputs, ['speakers']);
      final first = player.play(_tick, volume: 0.5);
      final second = player.play(_tick);
      expect(
        music.verdict,
        isA<SoundVerdict$GoOnAtLevel>().having((v) => v.level, 'level', 0.2),
      );
      expect(layer.played, [0.5, 1]);
      expect(await first.ended, SampleEnd.finished);
      expect(await second.ended, SampleEnd.finished);
      expect(layer.openedOutputs, ['speakers']);
      expect(
        music.verdict,
        isA<SoundVerdict$GoOn>().having((v) => v.playing, 'playing', isTrue),
      );
    });

    test('music that starts under a sample opens no second output', () async {
      final sample = player.play(_long);
      expect(layer.openedOutputs, ['speakers']);
      arbiter.file(const SoundClaim(SoundKind.music));
      await pumpEventQueue();
      expect(layer.openedOutputs, ['speakers']);
      sample.stop();
    });

    test('loading opens no output', () => expect(layer.openedOutputs, isEmpty));

    test('a sample goes on in the output that replaces a lost one', () async {
      layer.outputs.add(const SoundDevice(id: 'headphones', name: 'H'));
      final sample = player.play(_long);
      var isOver = false;
      sample.ended.whenComplete(() => isOver = true).ignore();
      layer.lose(SoundDeviceKind.output);
      await pumpEventQueue();
      expect(layer.openedOutputs, ['speakers', 'headphones']);
      expect(isOver, isFalse);
      sample.stop();
    });

    test('a machine with no output is silent and nothing more', () async {
      layer.outputs = [];
      expect(await player.play(_tick).ended, SampleEnd.silent);
    });
  });

  test('disposed hands leave the layer to its owner', () async {
    final layer = FakeSoundDeviceLayer();
    final hands = handsOver(layer);
    await hands.load(_long);
    final sample = hands.play(_long, volume: 0);
    await hands.dispose();
    expect(await sample.ended, isTrue);
    expect(await layer.holdOutput(null), isTrue);
    expect(await hands.play(_long, volume: 0).ended, isFalse);
    await layer.dispose();
  });

  test('a file unloaded while it is opened stays closed', () async {
    final layer = FakeSoundDeviceLayer();
    final hands = handsOver(layer);
    final loading = hands.load(_tick);
    hands.unload(_tick);
    await loading;
    await pumpEventQueue();
    expect(await hands.play(_tick, volume: 0).ended, isFalse);
    await hands.dispose();
    await layer.dispose();
  });

  test('what is no sound, missing, too large or too long is not opened, and '
      'the next file is', () async {
    final layer = FakeSoundDeviceLayer();
    final hands = DecodedSampleHands(
      SampleOutput.mixed(layer, longest: const Duration(milliseconds: 50)),
      assets: assets,
      largest: 1000 * 1000,
    );
    final tooLong = File('${directory.path}/long.wav')
      ..writeAsBytesSync(TestSamples.wav(frames: 2401));
    final tooLarge = File('${directory.path}/large.wav')
      ..writeAsBytesSync(Uint8List(1000 * 1000 + 1));
    for (final source in [
      _text,
      const SampleSource.asset('none.wav'),
      _long,
      none,
      SampleSource.file(tooLong.path),
      SampleSource.file(tooLarge.path),
    ]) {
      expect(await hands.load(source), isFalse, reason: '$source');
    }
    expect(await hands.load(_tick), isTrue);
    await hands.dispose();
    await layer.dispose();
  });

  group('Ogg/Opus', () {
    late FakeOggOpusCodec codec;
    late AssetBundle files;
    late FakeSoundDeviceLayer layer;

    setUp(() async {
      codec = FakeOggOpusCodec();
      layer = FakeSoundDeviceLayer();
      final encoder = await codec.startEncoder(
        const OggOpusSettings(bitrate: 32000),
      );
      final start = await encoder.add(Float32List(2400));
      files = TestAssets({
        'voice.ogg': Uint8List.fromList([...start, ...await encoder.finish()]),
        'tick.wav': TestSamples.wav(),
      });
    });
    tearDown(() => layer.dispose());

    DecodedSampleHands<SoundSamples> hands({
      OggOpusCodec? codec,
      Duration longest = const Duration(seconds: 1),
    }) => DecodedSampleHands(
      SampleOutput.mixed(layer, codec: codec, longest: longest),
      assets: files,
    );

    test('is read with the codec, and other files still are', () async {
      final reading = hands(codec: codec);
      for (final source in [_voice, _tick]) {
        expect(await reading.load(source), isTrue);
        expect(await reading.play(source, volume: 0).ended, isTrue);
      }
    });

    test('is not opened without a codec that works', () async {
      expect(await hands().load(_voice), isFalse);
      final unavailable = FakeOggOpusCodec(isAvailable: false);
      expect(await hands(codec: unavailable).load(_voice), isFalse);
      expect(await hands(codec: unavailable).load(_tick), isTrue);
    });

    test('that is too long is not opened', () async {
      const longest = Duration(milliseconds: 49);
      expect(await hands(codec: codec, longest: longest).load(_voice), isFalse);
    });
  });

  test('Windows and Linux have hands where they have a layer', () async {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final layer = FakeSoundDeviceLayer();
    final hands = PlatformSampleHands.forPlatform(layer: layer);
    expect(hands, isA<DecodedSampleHands<SoundSamples>>());
    expect(hands!.ringer, RingerMode.normal);
    expect(hands.isQuiet, isFalse);
    expect(PlatformSampleHands.forPlatform(), isNull);
    await hands.dispose();
    await layer.dispose();
  });
}

@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/src/sound/device/sound_device_layer_vm.dart';
import 'package:mpx_core/testing.dart';

const _closesAfter = Duration(milliseconds: 60);

SoundDeviceLayer$VM _silent() =>
    SoundDeviceLayer.open(isSilent: true, closesAfter: _closesAfter)!
        as SoundDeviceLayer$VM;

Float32List _all(double value, int length) =>
    Float32List(length)..fillRange(0, length, value);

/// Opens both devices in an isolate that ends without a dispose.
Future<void> _abandon(SendPort done) async {
  final layer = _silent();
  await layer.holdOutput(null);
  final recording = await layer.record();
  await recording!.blocks.first;
  Isolate.exit(done);
}

void main() {
  group('fake', () {
    SoundDeviceLayerContract.run(() {
      final layer = FakeSoundDeviceLayer(closesAfter: _closesAfter)
        ..outputs = [
          const SoundDevice(id: 'a', name: 'A', isDefault: true),
          const SoundDevice(id: 'b', name: 'B'),
        ]
        ..inputs = [
          const SoundDevice(id: 'c', name: 'C', isDefault: true),
          const SoundDevice(id: 'd', name: 'D'),
        ];
      return SoundDeviceLayerHarness(
        layer: layer,
        lose: layer.lose,
        feed: () => layer.feed(Float32List(10)),
      );
    });
  });

  // The library is built on the hosts the tests run on: see hook/build.dart.
  test('the host has the library', () {
    expect(_silent().dispose(), completes);
  });

  group('silent devices', () {
    SoundDeviceLayerContract.run(() {
      final layer = _silent();
      return SoundDeviceLayerHarness(layer: layer, lose: layer.lose);
    });
  });

  test('what an open output holds is known, and is heard before it '
      'closes', () async {
    final layer = SoundDeviceLayer.open(
      isSilent: true,
      closesAfter: Duration.zero,
    )!;
    addTearDown(layer.dispose);
    expect(layer.outputDelay, Duration.zero);
    await layer.holdOutput(null);
    final delay = layer.outputDelay;
    expect(delay, greaterThan(const Duration(milliseconds: 5)));
    expect(delay, lessThan(const Duration(milliseconds: 500)));
    layer.releaseOutput();
    final watch = Stopwatch()..start();
    while (layer.isOutputOpen) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(watch.elapsed, greaterThanOrEqualTo(delay));
    expect(layer.outputDelay, Duration.zero);
  });

  test('a device is found again by its id', () async {
    final layer = _silent();
    addTearDown(layer.dispose);
    final device = (await layer.devices(SoundDeviceKind.output)).first;
    expect(await layer.holdOutput(device.id), isTrue);
    expect(await layer.devices(SoundDeviceKind.output), contains(device));
  });

  test(
    'nothing is left to run after a dispose while a source sounds',
    () async {
      final timers = <Timer>[];
      await runZoned(
        () async {
          final layer = _silent()
            ..play(Float32List(SoundDeviceLayer.sampleRate));
          await layer.holdOutput(null);
          layer.releaseOutput();
          await layer.dispose();
        },
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, callback) {
            final timer = parent.createTimer(zone, duration, callback);
            timers.add(timer);
            return timer;
          },
        ),
      );
      expect(timers.where((timer) => timer.isActive), isEmpty);
    },
  );

  test('an isolate that ends without a dispose takes its devices along, '
      'and not the app', () async {
    for (var i = 0; i < 20; i++) {
      final done = ReceivePort();
      await Isolate.spawn(_abandon, done.sendPort, onExit: done.sendPort);
      await done.first;
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  });

  group('a file is read', () {
    late SoundDeviceLayer$VM layer;
    setUp(() => layer = _silent());
    tearDown(() => layer.dispose());

    Uint8List file(String name) =>
        File('test/sound/device/files/$name').readAsBytesSync();

    double loudest(SoundSamples samples) =>
        samples.values.fold(0, (a, b) => b.abs() > a ? b.abs() : a);

    // Each file is a tone a tenth of a second long. It peaks at 1/8 in one
    // channel, and 3 dB below that in each of two.
    test('from MP3, at another rate and with two channels', () async {
      final samples = (await layer.decode(file('tone.mp3')))!;
      expect(samples.channels, 2);
      // The encoder pads the ends.
      expect(samples.frames, inInclusiveRange(4700, 7500));
      expect(loudest(samples), closeTo(0.088, 0.02));
    });

    test('from FLAC, at half the rate', () async {
      final samples = (await layer.decode(file('tone.flac')))!;
      expect(samples.channels, 1);
      expect(samples.frames, closeTo(4800, 50));
      expect(loudest(samples), closeTo(0.125, 0.01));
    });

    test('and one cut short is read or refused, not more', () async {
      for (final name in ['tone.mp3', 'tone.flac']) {
        final whole = file(name);
        for (var end = 0; end < whole.length; end += 97) {
          await layer.decode(Uint8List.sublistView(whole, 0, end));
        }
      }
    });
  });

  // Mixed by hand, with no device open.
  group('mix', () {
    late SoundDeviceLayer$VM layer;

    setUp(
      () => layer = SoundDeviceLayer$VM.create(
        isSilent: true,
        closesAfter: _closesAfter,
        opensOutput: false,
      )!,
    );
    tearDown(() => layer.dispose());

    test('is the sum of the sources, each at its gain', () {
      layer
        ..play(_all(0.5, 4), gain: 0.5)
        ..play(Float32List.fromList([0.1, 0.2, 0.3, 0.4]), channels: 2);
      final out = layer.mix(5);
      final wanted = [0.35, 0.45, 0.55, 0.65, 0.25, 0.25, 0.25, 0.25, 0, 0];
      for (final (i, value) in wanted.indexed) {
        expect(out[i], closeTo(value, 1e-6), reason: '$i');
      }
    });

    test('fades to a gain, frame by frame and across mixes', () {
      final source = layer.play(_all(1, 1000), gain: 0)
        ..setGain(1, fade: const Duration(milliseconds: 1));
      final out = [...layer.mix(20), ...layer.mix(48)];
      for (var i = 0; i < 48; i++) {
        expect(out[i * 2], closeTo((i + 1) / 48, 1e-5), reason: '$i');
      }
      expect(out[48 * 2], 1);
      source.setGain(0.25);
      expect(layer.mix(1), [0.25, 0.25]);
    });

    test('takes in more frames than one block', () {
      layer.play(_all(0.25, 3000));
      final out = layer.mix(4000);
      expect(out.sublist(0, 6000), everyElement(0.25));
      expect(out.sublist(6000), everyElement(0));
    });

    test('an ended source leaves room for others', () async {
      final first = [for (var i = 0; i < 64; i++) layer.play(_all(1, 1))];
      expect(await layer.play(_all(1, 1)).ended, isFalse);
      layer
        ..mix(1)
        ..mix(1);
      expect(await Future.wait([for (final s in first) s.ended]), [
        for (final _ in first) true,
      ]);
      layer.play(_all(1, 1));
      expect(layer.mix(1), [1, 1]);
    });
  });

  test('the bindings name what the header does', () {
    final header = File(
      'native/device/include/mpx_sound_device.h',
    ).readAsStringSync();
    final bindings = File(
      'lib/src/sound/device/device_symbols.dart',
    ).readAsStringSync();
    Set<String> functions(RegExp pattern, String text) => {
      for (final match in pattern.allMatches(text)) match[1]!,
    };
    expect(
      functions(RegExp("symbol: '(.*?)'"), bindings),
      functions(RegExp(r'MPX_SOUND_EXPORT [\w *]*?(mpx_\w+)\('), header),
    );
    int value(String name) =>
        int.parse(RegExp('#define $name (\\d+)').firstMatch(header)![1]!);
    expect(value('MPX_SOUND_ID_SIZE'), 520);
    expect(value('MPX_SOUND_RATE'), SoundDeviceLayer.sampleRate);
  });

  group('a device that hangs', () {
    late SoundDeviceLayer$VM layer;
    setUp(() {
      layer =
          SoundDeviceLayer.open(
                isSilent: true,
                closesAfter: _closesAfter,
                limit: const Duration(milliseconds: 200),
              )!
              as SoundDeviceLayer$VM;
      addTearDown(layer.dispose);
    });

    test('opens no output, and what sounds ends unheard', () async {
      layer.stall(const Duration(milliseconds: 900));
      final source = layer.play(Float32List(SoundDeviceLayer.sampleRate));
      final waited = Stopwatch()..start();
      expect(await layer.holdOutput(null), isFalse);
      expect(await source.ended, isFalse);
      expect(waited.elapsedMilliseconds, inInclusiveRange(150, 700));
      expect(layer.isOutputOpen, isFalse);
    });

    test('is closed again when it opens after all, for nobody', () async {
      layer.stall(const Duration(milliseconds: 400));
      expect(await layer.holdOutput(null), isFalse);
      layer.releaseOutput();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      // One that is still open has something to lose.
      expect(await layer.lose(SoundDeviceKind.output), isFalse);
    });

    test('records nothing, and lets the next recording be', () async {
      layer.stall(const Duration(milliseconds: 400));
      expect(await layer.record(), isNull);
      // It waits for the one that hangs, less than its limit by now.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final recording = await layer.record();
      expect(recording, isNotNull);
      expect(await recording!.blocks.first, isNotEmpty);
      await recording.stop();
    });

    test('does not close the output opened after it', () async {
      layer.stall(const Duration(milliseconds: 300));
      expect(await layer.holdOutput(null), isFalse);
      expect(await layer.holdOutput(null), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(await layer.lose(SoundDeviceKind.output), isTrue);
    });
  });
}

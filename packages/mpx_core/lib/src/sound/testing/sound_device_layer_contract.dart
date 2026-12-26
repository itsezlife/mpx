import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/sound/device/sound_device_layer.dart';

/// What a [SoundDeviceLayer] contract run needs besides the layer.
final class SoundDeviceLayerHarness {
  /// Creates a harness around [layer].
  const SoundDeviceLayerHarness({
    required this.layer,
    required this.lose,
    this.feed,
  });

  /// The layer under test, over devices that nobody hears. After [lose] there
  /// is still one of each kind to open. Its [SoundDeviceLayer.closesAfter] is
  /// short: the tests wait for it.
  final SoundDeviceLayer layer;

  /// Makes the open device of a kind stop by itself.
  final FutureOr<void> Function(SoundDeviceKind kind) lose;

  /// Makes the open input record something. Null where it does so by itself.
  final void Function()? feed;
}

/// The contract every [SoundDeviceLayer] meets; see its documentation. No
/// test of it makes a sound.
abstract final class SoundDeviceLayerContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<SoundDeviceLayerHarness> Function() create) {
    group('SoundDeviceLayer contract', () {
      late SoundDeviceLayerHarness harness;
      late SoundDeviceLayer layer;
      late List<SoundDeviceEvent> events;

      final tenth = Float32List(SoundDeviceLayer.sampleRate ~/ 10);
      final minute = Float32List(SoundDeviceLayer.sampleRate * 60);

      Future<void> closed() async {
        final waited = Stopwatch()..start();
        while (layer.isOutputOpen && waited.elapsed.inSeconds < 5) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        expect(layer.isOutputOpen, isFalse);
      }

      /// A WAV file of 16-bit [values] at the layer's rate.
      Uint8List wav(List<int> values, {int channels = 1}) {
        final head = ByteData(44);
        void text(int at, String text) {
          for (final (i, unit) in text.codeUnits.indexed) {
            head.setUint8(at + i, unit);
          }
        }

        final size = values.length * 2;
        text(0, 'RIFF');
        head.setUint32(4, 36 + size, Endian.little);
        text(8, 'WAVEfmt ');
        head
          ..setUint32(16, 16, Endian.little)
          ..setUint16(20, 1, Endian.little)
          ..setUint16(22, channels, Endian.little)
          ..setUint32(24, SoundDeviceLayer.sampleRate, Endian.little)
          ..setUint32(
            28,
            SoundDeviceLayer.sampleRate * channels * 2,
            Endian.little,
          )
          ..setUint16(32, channels * 2, Endian.little)
          ..setUint16(34, 16, Endian.little);
        text(36, 'data');
        head.setUint32(40, size, Endian.little);
        final data = ByteData(size);
        for (final (i, value) in values.indexed) {
          data.setInt16(i * 2, value, Endian.little);
        }
        return Uint8List.fromList([
          ...head.buffer.asUint8List(),
          ...data.buffer.asUint8List(),
        ]);
      }

      setUp(() async {
        harness = await create();
        layer = harness.layer;
        events = [];
        layer.events.listen(events.add);
      });
      tearDown(() => layer.dispose());

      test('lists the devices of each kind, each once', () async {
        for (final kind in SoundDeviceKind.values) {
          final found = await layer.devices(kind);
          expect(found, isNotEmpty);
          expect({for (final device in found) device.id}.length, found.length);
          expect(
            found.where((device) => device.isDefault).length,
            lessThanOrEqualTo(1),
          );
        }
      });

      test('a held output is open until it is released', () async {
        expect(layer.isOutputOpen, isFalse);
        expect(await layer.holdOutput(null), isTrue);
        expect(await layer.holdOutput(null), isTrue);
        await Future<void>.delayed(layer.closesAfter * 2);
        expect(layer.isOutputOpen, isTrue);
        layer.releaseOutput();
        expect(layer.isOutputOpen, isTrue);
        await closed();
        expect(events, isEmpty);
      });

      test('a device that is not there is replaced by the default', () async {
        expect(await layer.holdOutput('no such device'), isTrue);
        layer.chooseInput('no such device');
        expect(await layer.record(), isNotNull);
      });

      test('a source opens the output, sounds and ends', () async {
        final source = layer.play(tenth);
        expect(await source.ended, isTrue);
        source
          ..setGain(0)
          ..stop();
        await closed();
      });

      test('a source that is stopped ends, beside another', () async {
        final other = layer.play(minute, gain: 0.5);
        final source = layer.play(minute, channels: 2);
        await layer.holdOutput(null);
        source
          ..setGain(0.2, fade: const Duration(milliseconds: 10))
          ..stop()
          ..stop();
        expect(await source.ended, isTrue);
        expect(layer.isOutputOpen, isTrue);
        other.stop();
        expect(await other.ended, isTrue);
      });

      test('a lost output is told once, and what sounds goes on', () async {
        final source = layer.play(minute);
        var isOver = false;
        unawaited(source.ended.whenComplete(() => isOver = true));
        await layer.holdOutput(null);
        await harness.lose(SoundDeviceKind.output);
        await pumpEventQueue();
        expect(events, [SoundDeviceEvent.outputLost]);
        expect(await layer.holdOutput(null), isTrue);
        expect(isOver, isFalse);
        source.stop();
        expect(await source.ended, isTrue);
      });

      test('reads a file into samples', () async {
        final one = await layer.decode(wav([0, 16384, -16384]));
        expect(one!.channels, 1);
        expect(one.frames, 3);
        expect(one.values, [0, 0.5, -0.5]);
        final two = await layer.decode(wav([0, 8192, 0, 8192], channels: 2));
        expect(two!.channels, 2);
        expect(two.frames, 2);
        expect(two.values, [0, 0.25, 0, 0.25]);
        expect(layer.isOutputOpen, isFalse);
      });

      test('reads nothing from what is no sound, or too long', () async {
        expect(await layer.decode(Uint8List(0)), isNull);
        expect(await layer.decode(Uint8List(1000)), isNull);
        final second = wav(List.filled(SoundDeviceLayer.sampleRate, 0));
        expect(
          await layer.decode(second, longest: const Duration(seconds: 1)),
          isNotNull,
        );
        expect(
          await layer.decode(
            second,
            longest: const Duration(milliseconds: 999),
          ),
          isNull,
        );
      });

      test('records, one at a time, until it is stopped', () async {
        final recording = await layer.record();
        expect(await layer.record(), isNull);
        final blocks = StreamIterator(recording!.blocks);
        harness.feed?.call();
        expect(await blocks.moveNext(), isTrue);
        expect(blocks.current, isNotEmpty);
        await recording.stop();
        await recording.stop();
        while (await blocks.moveNext()) {}
        expect(events, isEmpty);
        expect(await layer.record(), isNotNull);
      });

      test('a lost input ends the recording', () async {
        final recording = await layer.record();
        final isOver = recording!.blocks.drain<void>();
        await harness.lose(SoundDeviceKind.input);
        await isOver;
        await pumpEventQueue();
        expect(events, [SoundDeviceEvent.inputLost]);
        expect(await layer.record(), isNotNull);
      });

      test('ends everything when disposed and does nothing more', () async {
        final source = layer.play(minute);
        final recording = await layer.record();
        final isOver = recording!.blocks.drain<void>();
        await layer.dispose();
        await layer.dispose();
        await source.ended;
        await isOver;
        expect(layer.isOutputOpen, isFalse);
        expect(await layer.play(tenth).ended, isFalse);
        expect(await layer.holdOutput(null), isFalse);
        expect(await layer.record(), isNull);
        expect(await layer.decode(wav([0])), isNull);
        expect(await layer.devices(SoundDeviceKind.output), isEmpty);
      });
    });
  }
}

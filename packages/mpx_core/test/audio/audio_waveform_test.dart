import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

void main() {
  const codec = AudioWaveformCodec();

  group('packing', () {
    test('100 peaks are 63 bytes and come back the same', () {
      final waveform = AudioWaveform([for (var i = 0; i < 100; i++) i % 32]);
      final bytes = codec.encode(waveform);
      expect(bytes, hasLength(63));
      expect(codec.decode(bytes), waveform);
    });

    test('a peak takes 5 bits, the low one first, across bytes', () {
      expect(codec.encode(AudioWaveform(const [1, 2, 31])), [0x41, 0x7C]);
      expect(codec.decode(Uint8List.fromList([0x41, 0x7C])).peaks, [1, 2, 31]);
    });

    test('any length and any bits unpack to peaks of 0 to 31', () {
      final random = math.Random(7);
      for (var length = 0; length < 200; length++) {
        final bytes = Uint8List.fromList([
          for (var i = 0; i < length; i++) random.nextInt(256),
        ]);
        final peaks = codec.decode(bytes).peaks;
        expect(peaks, hasLength(length * 8 ~/ 5));
        expect(peaks, everyElement(inInclusiveRange(0, 31)));
      }
    });

    test('bits after the last whole peak are ignored', () {
      final clean = codec.encode(AudioWaveform(List.filled(100, 9)));
      final stray = Uint8List.fromList(clean)..[62] |= 0xF0;
      expect(codec.decode(stray), codec.decode(clean));
    });

    test('planted zeros are kept as they came', () {
      final planted = AudioWaveform([
        for (var i = 0; i < 100; i++) i.isEven ? 20 : 0,
      ]);
      expect(codec.decode(codec.encode(planted)), planted);
    });
  });

  test('a peak out of range is brought into it', () {
    expect(AudioWaveform(const [-4, 12, 90]).peaks, [0, 12, 31]);
    expect(() => AudioWaveform(const [1]).peaks[0] = 2, throwsUnsupportedError);
  });

  group('from sound', () {
    AudioWaveform build(List<Float32List> blocks, {int length = 100}) {
      final builder = AudioWaveformBuilder(length: length);
      blocks.forEach(builder.add);
      return builder.waveform;
    }

    test('has its length whatever the sound lasted', () {
      for (final samples in [1, 47, 480, 4800, 48000, 1234567]) {
        final peaks = build([
          Float32List(samples)..fillRange(0, samples, .5),
        ]).peaks;
        expect(peaks, hasLength(100), reason: '$samples samples');
        // A steady sound is a flat line: no hole where a take is short.
        expect(peaks.toSet(), {17}, reason: '$samples samples');
      }
    });

    test('no sound and silence are flat', () {
      expect(build(const []).peaks, List.filled(100, 0));
      expect(build([Float32List(96000)]).peaks, List.filled(100, 0));
    });

    test('a peak shows where it is', () {
      const seconds = 10;
      final samples = Float32List(48000 * seconds);
      samples[48000 * 7 + 100] = -1;
      final peaks = build([samples]).peaks;
      expect(peaks[70], 31);
      expect([...peaks]..removeAt(70), everyElement(0));
    });

    test('a quiet take is not blown up to a loud one', () {
      final quiet = Float32List(48000)..fillRange(0, 48000, .01);
      expect(build([quiet]).peaks, everyElement(lessThan(5)));
    });

    test('is the same however the sound is cut into blocks', () {
      final random = math.Random(3);
      final samples = Float32List.fromList([
        for (var i = 0; i < 123457; i++)
          math.sin(i / 9000) * (random.nextDouble() * 2 - 1),
      ]);
      final whole = build([samples]);
      final blocks = <Float32List>[];
      for (var at = 0; at < samples.length;) {
        final end = math.min(at + 1 + random.nextInt(3000), samples.length);
        blocks.add(Float32List.sublistView(samples, at, end));
        at = end;
      }
      expect(build(blocks), whole);
    });

    test('is there while the sound still comes', () {
      final builder = AudioWaveformBuilder(length: 10)
        ..add(Float32List(48000)..fillRange(0, 48000, .5));
      expect(builder.waveform.peaks, List.filled(10, 17));
      builder.add(Float32List(48000));
      expect(builder.waveform.peaks, [
        ...List.filled(5, 31),
        ...List.filled(5, 0),
      ]);
    });

    test('a host sets its own scale', () {
      final builder = AudioWaveformBuilder(length: 4, headroom: 1, floor: 0)
        ..add(Float32List(4800)..fillRange(0, 4800, .001));
      expect(builder.waveform.peaks, List.filled(4, 31));
    });
  });
}

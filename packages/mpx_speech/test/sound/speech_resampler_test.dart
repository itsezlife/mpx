import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_speech/mpx_speech.dart';

/// Half a full scale of a tone of [hertz].
Float32List _tone(double hertz, {required int rate, int length = 48000}) =>
    Float32List.fromList([
      for (var i = 0; i < length; i++)
        0.5 * math.sin(2 * math.pi * hertz * i / rate),
    ]);

/// How loud [sound] is against the tone that went in, in decibels; its edges
/// are left out.
double _level(List<num> sound, {double scale = 1}) {
  final middle = sound.sublist(200, sound.length - 200);
  var sum = 0.0;
  for (final sample in middle) {
    sum += sample * sample / scale / scale;
  }
  final root = math.sqrt(sum / middle.length);
  return 20 * math.log(root / (0.5 / math.sqrt2) + 1e-9) / math.ln10;
}

List<T> _inBlocks<T>(
  Float32List sound,
  List<int> lengths,
  List<T> Function(Float32List block) add,
) {
  final out = <T>[];
  for (var from = 0, i = 0; from < sound.length; i++) {
    final to = math.min(from + lengths[i % lengths.length], sound.length);
    out.addAll(add(Float32List.sublistView(sound, from, to)));
    from = to;
  }
  return out;
}

void main() {
  group('a file', () {
    test('at 48 kHz in two channels: the mean of six', () {
      expect(
        ClipResampler(sampleRate: 48000, channels: 2).add(
          Float32List.fromList([
            0, 0.5, 0.25, 0.25, 0.5, 0, //
            -1, -1, -1, -1, -0.25, -0.25, //
            1, 1,
          ]),
        ),
        [0.25, -0.75],
      );
    });

    test('at 16 kHz only its channels become one', () {
      expect(
        ClipResampler(
          sampleRate: 16000,
          channels: 2,
        ).add(Float32List.fromList([1, 0, -0.5, -0.5])),
        [0.5, -0.5],
      );
    });

    test('at 8 kHz a sample comes between two', () {
      expect(
        ClipResampler(
          sampleRate: 8000,
        ).add(Float32List.fromList([0, 0.5, 1, 0])),
        [0, 0.25, 0.5, 0.75, 1, 0.5],
      );
    });

    test('at 24 kHz each is at two thirds of the way', () {
      final ramp = Float32List.fromList([for (var i = 0; i < 7; i++) i / 8]);
      expect(ClipResampler(sampleRate: 24000).add(ramp), [
        0,
        0.1875,
        0.375,
        0.5625,
      ]);
    });

    for (final rate in [8000, 11025, 22050, 32000, 44100, 48000]) {
      test('a tone of 440 Hz at $rate Hz keeps its level and its pitch', () {
        final sound = ClipResampler(
          sampleRate: rate,
        ).add(_tone(440, rate: rate, length: rate * 2));
        expect(sound.length, closeTo(32000, 2));
        expect(_level(sound), closeTo(0, 0.15));
        var rises = 0;
        for (var i = 1; i < sound.length; i++) {
          if (sound[i - 1] < 0 && sound[i] >= 0) rises++;
        }
        expect(rises, closeTo(880, 2));
      });
    }

    test('does not drift in an hour', () {
      final resampler = ClipResampler(sampleRate: 44100);
      final second = Float32List(44100);
      var length = 0;
      for (var i = 0; i < 3600; i++) {
        length += resampler.add(second).length;
      }
      expect(length, closeTo(3600 * 16000, 1));
    });
  });

  group('live', () {
    // The response of the filter, computed apart from this code.
    for (final (hertz, decibels, within) in [
      (100.0, 0.0, 0.05),
      (1000.0, 0.0, 0.05),
      (3000.0, 0.0, 0.05),
      (6000.0, -0.39, 0.05),
      (7200.0, -6.02, 0.05),
      (8100.0, -19.5, 1.5),
      (9000.0, -51.64, 1.0),
    ]) {
      test('a tone of $hertz Hz comes at $decibels dB', () {
        final sound = LiveResampler(
          sampleRate: 48000,
        ).add(_tone(hertz, rate: 48000));
        expect(sound.length, 16000);
        expect(_level(sound, scale: 32767), closeTo(decibels, within));
      });
    }

    test('what the lower rate cannot hold is silent', () {
      for (final hertz in [10000.0, 12000.0, 15000.0, 20000.0]) {
        final sound = LiveResampler(
          sampleRate: 48000,
        ).add(_tone(hertz, rate: 48000));
        expect(
          sound.skip(50).every((sample) => sample.abs() <= 2),
          isTrue,
          reason: '$hertz',
        );
      }
    });

    test('a single sample becomes the filter', () {
      // Every third of its 63 values, computed apart from this code.
      final impulse = Float32List(63)..[0] = 1;
      expect(LiveResampler(sampleRate: 48000).add(impulse), [
        1, -6, 10, 0, -51, 184, -454, 943, -1876, 4877, 8403, //
        -1432, 374, 0, -118, 121, -82, 42, -16, 3, 0,
      ]);
    });

    test('a level stays, and too loud a one is cut', () {
      for (final (level, expected) in [
        (0.5, 16384),
        (1.0, 32767),
        (1.5, 32767),
        (-1.5, -32768),
      ]) {
        final sound = LiveResampler(
          sampleRate: 48000,
        ).add(Float32List(960)..fillRange(0, 960, level));
        expect(sound.last, closeTo(expected, 1));
      }
    });

    test('other rates', () {
      for (final rate in [16000, 32000, 44100, 96000, 8000]) {
        final sound = LiveResampler(
          sampleRate: rate,
        ).add(_tone(440, rate: rate, length: rate));
        expect(sound.length, closeTo(16000, 2), reason: '$rate');
        expect(_level(sound, scale: 32767), closeTo(0, 0.15), reason: '$rate');
      }
    });
  });

  test('it does not matter how a sound is cut', () {
    for (final rate in [8000, 16000, 44100, 48000]) {
      final sound = _tone(700, rate: rate, length: 9600);
      final live = LiveResampler(sampleRate: rate).add(sound);
      final clip = ClipResampler(sampleRate: rate).add(sound);
      for (final lengths in [
        [960],
        [1],
        [1, 2, 441, 7, 64],
      ]) {
        expect(
          _inBlocks(sound, lengths, LiveResampler(sampleRate: rate).add),
          live,
          reason: '$rate in $lengths',
        );
        expect(
          _inBlocks(sound, lengths, ClipResampler(sampleRate: rate).add),
          clip,
          reason: '$rate in $lengths',
        );
      }
    }
  });
}

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// How loud a sound is along its length: a row of peaks, each 0 to [maxPeak].
///
/// It is what a row draws before the sound is there. Its stored form is
/// [AudioWaveformCodec]'s; [AudioWaveformBuilder] makes one from samples.
@immutable
final class AudioWaveform {
  /// Creates a waveform of [peaks]; one outside 0 to [maxPeak] is brought into
  /// it.
  AudioWaveform(Iterable<int> peaks)
    : peaks = Uint8List.fromList([
        for (final peak in peaks) peak.clamp(0, maxPeak),
      ]).asUnmodifiableView();

  /// The loudest a peak can be: what 5 bits hold.
  static const int maxPeak = 31;

  /// How many peaks the waveform of a recording has.
  static const int standardLength = 100;

  /// The peaks, from the start of the sound to its end. Any number of them:
  /// a file made elsewhere may carry fewer or more than [standardLength].
  final Uint8List peaks;

  @override
  bool operator ==(Object other) =>
      other is AudioWaveform && listEquals(other.peaks, peaks);

  @override
  int get hashCode => Object.hashAll(peaks);

  @override
  String toString() => 'AudioWaveform(${peaks.length} peaks)';
}

/// The packed form of an [AudioWaveform]: 5 bits a peak, the low bit first,
/// with no gap between peaks, so 100 peaks are 63 bytes.
///
/// Decoding never fails. It gives every whole peak the bytes hold and ignores
/// the bits left after the last one. The form does not say how many peaks were
/// packed: where the unused bits would hold one more peak (5 peaks in 4 bytes,
/// for one), a peak of 0 comes back at the end.
final class AudioWaveformCodec extends Codec<AudioWaveform, Uint8List> {
  /// Creates the codec.
  const AudioWaveformCodec();

  @override
  Converter<AudioWaveform, Uint8List> get encoder =>
      const _AudioWaveformEncoder();

  @override
  Converter<Uint8List, AudioWaveform> get decoder =>
      const _AudioWaveformDecoder();
}

const int _bitsPerPeak = 5;

final class _AudioWaveformEncoder extends Converter<AudioWaveform, Uint8List> {
  const _AudioWaveformEncoder();

  @override
  Uint8List convert(AudioWaveform input) {
    final peaks = input.peaks;
    final bytes = Uint8List((peaks.length * _bitsPerPeak + 7) ~/ 8);
    for (var i = 0; i < peaks.length; i++) {
      final bit = i * _bitsPerPeak;
      final shifted = peaks[i] << (bit % 8);
      bytes[bit ~/ 8] |= shifted & 0xFF;
      if (shifted > 0xFF) bytes[bit ~/ 8 + 1] |= shifted >> 8;
    }
    return bytes;
  }
}

final class _AudioWaveformDecoder extends Converter<Uint8List, AudioWaveform> {
  const _AudioWaveformDecoder();

  @override
  AudioWaveform convert(Uint8List input) => AudioWaveform(
    Iterable.generate(input.length * 8 ~/ _bitsPerPeak, (i) {
      final bit = i * _bitsPerPeak;
      final low = input[bit ~/ 8];
      final high = bit ~/ 8 + 1 < input.length ? input[bit ~/ 8 + 1] : 0;
      return ((high << 8 | low) >> (bit % 8)) & AudioWaveform.maxPeak;
    }),
  );
}

/// Makes the [AudioWaveform] of a sound from its samples, while they come.
///
/// It keeps the loudest sample of each stretch of sound. When it holds twice
/// the peaks it needs, neighbours are folded into one and a stretch gets twice
/// as long, so a take of any length costs the same memory and [waveform] can
/// be asked at any moment.
///
/// The same samples give the same waveform however they are cut into blocks.
final class AudioWaveformBuilder {
  /// Creates a builder of a waveform of [length] peaks.
  ///
  /// A peak of the full height is as loud as [headroom] times the average
  /// peak, so one shout does not flatten the rest; it is never quieter than
  /// [floor] (a sample's size, 0 to 1), so noise is not drawn as speech.
  AudioWaveformBuilder({
    this.length = AudioWaveform.standardLength,
    this.headroom = 1.8,
    this.floor = 2500 / 32768,
  }) : assert(length > 0, 'A waveform has one peak at least.'),
       assert(headroom > 0, 'headroom must be positive.'),
       assert(floor >= 0, 'floor cannot be negative.'),
       _peaks = Float64List(length * 2);

  /// How many peaks [waveform] has.
  final int length;

  /// How many average peaks high the full height is.
  final double headroom;

  /// The quietest sample the full height may stand for, 0 to 1.
  final double floor;

  final Float64List _peaks;
  int _count = 0;

  /// Samples in one peak: about a millisecond at first.
  int _stretch = 48;
  int _inStretch = 0;
  double _peak = 0;

  /// Adds the next samples, each -1 to 1. The channels of a sound with more
  /// than one are interleaved; the loudest counts.
  void add(Float32List samples) {
    for (final sample in samples) {
      final loudness = sample.abs();
      if (loudness > _peak) _peak = loudness;
      if (++_inStretch == _stretch) _endStretch();
    }
  }

  void _endStretch() {
    _peaks[_count++] = _peak;
    _peak = 0;
    _inStretch = 0;
    if (_count < _peaks.length) return;
    for (var i = 0; i < length; i++) {
      _peaks[i] = math.max(_peaks[i * 2], _peaks[i * 2 + 1]);
    }
    _count = length;
    _stretch *= 2;
  }

  /// The waveform of the samples so far; flat when there are none.
  AudioWaveform get waveform {
    // The stretch still filling counts as it is.
    final count = _count + (_inStretch > 0 ? 1 : 0);
    if (count == 0) return AudioWaveform(Uint8List(length));
    final folded = Float64List(length);
    var sum = 0.0;
    for (var i = 0; i < length; i++) {
      final start = i * count ~/ length;
      // With fewer stretches than peaks one stretch serves several.
      final end = math.max((i + 1) * count ~/ length, start + 1);
      var peak = 0.0;
      for (var at = start; at < end; at++) {
        peak = math.max(peak, at < _count ? _peaks[at] : _peak);
      }
      folded[i] = peak;
      sum += peak;
    }
    final full = math.max(sum / length * headroom, floor);
    if (full <= 0) return AudioWaveform(Uint8List(length));
    return AudioWaveform([
      for (final peak in folded)
        math.min(peak / full, 1) * AudioWaveform.maxPeak ~/ 1,
    ]);
  }
}

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// How loud what plays is now.
@immutable
final class PlaybackLevel {
  /// A level of [loudness], and of each of [bands] where its rule tells them.
  const PlaybackLevel(this.loudness, {this.bands = const []});

  /// Nothing to hear.
  static const PlaybackLevel silent = PlaybackLevel(0);

  /// The whole of it: 0 for silence, 1 for loud. A rule may go over 1.
  final double loudness;

  /// The strength of each band, the lowest first, 0 to 1.
  final List<double> bands;

  @override
  bool operator ==(Object other) =>
      other is PlaybackLevel &&
      other.loudness == loudness &&
      listEquals(other.bands, bands);

  @override
  int get hashCode => Object.hash(loudness, Object.hashAll(bands));

  @override
  String toString() => 'PlaybackLevel($loudness, $bands)';
}

/// How a slot's level is read from the sound that plays. A host may write one
/// of its own: it is given the samples and says what they come to.
abstract interface class PlaybackLevelRule {
  /// The kinds that have a level.
  Set<SoundKind> get kinds;

  /// How often it is read.
  Duration get every;

  /// How many samples it is read from, one channel, at the sound's own rate.
  int get samples;

  /// The level of [sound]: samples of -1 to 1 as the file has them, whatever
  /// the volume. There may be fewer than [samples].
  PlaybackLevel levelOf(Float32List sound);
}

/// The loudest sample, as iOS shows it.
@immutable
final class PlaybackPeakRule implements PlaybackLevelRule {
  /// Creates a rule.
  const PlaybackPeakRule({
    this.kinds = const {SoundKind.voiceMessage},
    this.every = const Duration(milliseconds: 25),
    this.samples = 1200,
    this.gain = 32768 / 4000,
  });

  @override
  final Set<SoundKind> kinds;

  @override
  final Duration every;

  @override
  final int samples;

  /// What the loudest sample is multiplied by; speech stays far under 1.
  final double gain;

  @override
  PlaybackLevel levelOf(Float32List sound) {
    var loudest = 0.0;
    for (final sample in sound) {
      loudest = math.max(loudest, sample.abs());
    }
    return PlaybackLevel(loudest * gain);
  }

  @override
  bool operator ==(Object other) =>
      other is PlaybackPeakRule &&
      setEquals(other.kinds, kinds) &&
      other.every == every &&
      other.samples == samples &&
      other.gain == gain;

  @override
  int get hashCode => Object.hash(kinds.length, every, samples, gain);
}

/// The strength of a few frequencies, as Android shows it.
///
/// It reads the sound by its fine part ([byFinePart]), so it tells that there is
/// a sound rather than how loud one is: speech is a level of about 0.6 however
/// quiet it was recorded, its bands another at every reading, and only a pause
/// is silence. Read as it is, speech never gets near [floor].
@immutable
final class PlaybackSpectrumRule implements PlaybackLevelRule {
  /// Creates a rule. [samples] is a power of two.
  const PlaybackSpectrumRule({
    this.kinds = const {SoundKind.voiceMessage, SoundKind.music},
    this.every = const Duration(milliseconds: 64),
    this.samples = 1024,
    this.bands = 6,
    this.full = 30,
    this.floor = 0.4,
    this.byFinePart = true,
  });

  @override
  final Set<SoundKind> kinds;

  @override
  final Duration every;

  @override
  final int samples;

  /// How many frequencies are told, evenly apart.
  final int bands;

  /// The strength that counts as 1.
  final double full;

  /// A loudness under this is silence.
  final double floor;

  /// Whether a sample counts by the lower half of its 16 bits first: a sound
  /// over a few hundredths of the loudest is then as strong as the loudest, and
  /// spread over all frequencies.
  final bool byFinePart;

  @override
  PlaybackLevel levelOf(Float32List sound) {
    final strengths = _strengthsOf(sound);
    var sum = 0.0;
    for (final strength in strengths) {
      sum += strength * strength;
    }
    final loudness = math.sqrt(sum / samples);
    if (loudness < floor) return PlaybackLevel.silent;
    return PlaybackLevel(
      loudness,
      bands: [
        for (var band = 0; band < bands; band++)
          strengths[band * (samples ~/ bands)],
      ],
    );
  }

  // How strong each of [samples] frequencies is, out of [full].
  Float64List _strengthsOf(Float32List sound) {
    assert(samples & (samples - 1) == 0, 'the samples are a power of two');
    final real = Float64List(samples);
    final imaginary = Float64List(samples);
    // In the order the halves are put together in: the bits turned round.
    for (var at = 0, to = 0; at < samples; at++) {
      if (at < sound.length) {
        real[to] = byFinePart ? _finePartOf(sound[at]) : sound[at];
      }
      var bit = samples >> 1;
      while (bit > 0 && to & bit != 0) {
        to ^= bit;
        bit >>= 1;
      }
      to |= bit;
    }
    for (var half = 1; half < samples; half *= 2) {
      for (var turn = 0; turn < half; turn++) {
        final angle = -math.pi * turn / half;
        final cos = math.cos(angle);
        final sin = math.sin(angle);
        for (var a = turn; a < samples; a += half * 2) {
          final b = a + half;
          final x = real[b] * cos - imaginary[b] * sin;
          final y = real[b] * sin + imaginary[b] * cos;
          real[b] = real[a] - x;
          imaginary[b] = imaginary[a] - y;
          real[a] += x;
          imaginary[a] += y;
        }
      }
    }
    for (var at = 0; at < samples; at++) {
      final strength = math.sqrt(
        real[at] * real[at] + imaginary[at] * imaginary[at],
      );
      real[at] = math.min(1, strength / full);
    }
    return real;
  }

  // The two bytes of [sample] the other way round.
  static double _finePartOf(double sample) {
    final bits = (sample * 32768).round().clamp(-32768, 32767) & 0xffff;
    return (((bits & 0xff) << 8) | (bits >> 8)).toSigned(16) / 32768;
  }

  @override
  bool operator ==(Object other) =>
      other is PlaybackSpectrumRule &&
      setEquals(other.kinds, kinds) &&
      other.every == every &&
      other.samples == samples &&
      other.bands == bands &&
      other.full == full &&
      other.floor == floor &&
      other.byFinePart == byFinePart;

  @override
  int get hashCode =>
      Object.hash(kinds.length, every, samples, bands, full, floor, byFinePart);
}

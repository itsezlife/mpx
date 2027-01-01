import 'dart:math' as math;
import 'dart:typed_data';

/// Samples a second of the sound recognisers hear, in one channel.
abstract final class SpeechSound {
  /// The rate.
  static const int sampleRate = 16000;
}

/// Makes the sound of a file what a recogniser hears: the mean of its
/// channels at [SpeechSound.sampleRate].
///
/// Three samples become their mean at 48 kHz, which is fast and good enough
/// for speech. Other rates are interpolated. It carries on from block to block,
/// so that it does not matter how a sound is cut.
final class ClipResampler {
  /// Takes [channels] interleaved channels at [sampleRate].
  ClipResampler({required int sampleRate, this.channels = 1})
    : _step = switch (sampleRate) {
        SpeechSound.sampleRate => _Same(),
        SpeechSound.sampleRate * 3 => _MeanOfThree(),
        _ => _Linear(sampleRate),
      } {
    RangeError.checkValueInInterval(channels, 1, 255, 'channels');
  }

  /// How many channels a block has.
  final int channels;

  final _Step _step;

  /// The sound of the next [block], which has whole samples of every channel.
  Float32List add(Float32List block) {
    final channels = this.channels;
    final length = block.length ~/ channels;
    final out = Float32List(_step.countFor(length));
    var at = 0;
    for (var i = 0, from = 0; i < length; i++) {
      var sum = 0.0;
      for (var channel = 0; channel < channels; channel++) {
        sum += block[from++];
      }
      at = _step.add(sum / channels, out, at);
    }
    return out;
  }
}

/// Makes live sound what a recogniser hears, kept small: whole numbers of 16
/// bits at [SpeechSound.sampleRate].
///
/// From a multiple of that rate, as a microphone's 48 kHz, every so many a
/// sample is taken after a filter that removes what the lower rate cannot hold.
/// Other rates are interpolated. It carries on from block to block.
final class LiveResampler {
  /// Takes one channel at [sampleRate].
  LiveResampler({required int sampleRate})
    : _step = switch (sampleRate) {
        SpeechSound.sampleRate => _Same(),
        > 0 when sampleRate % SpeechSound.sampleRate == 0 => _Filter(
          sampleRate ~/ SpeechSound.sampleRate,
        ),
        _ => _Linear(sampleRate),
      },
      // The most one sample can become.
      _few = Float32List(SpeechSound.sampleRate ~/ sampleRate + 2);

  final _Step _step;
  final Float32List _few;

  /// The sound of the next [block].
  Int16List add(Float32List block) {
    final out = Int16List(_step.countFor(block.length));
    var at = 0;
    for (var i = 0; i < block.length; i++) {
      final count = _step.add(block[i], _few, 0);
      for (var j = 0; j < count; j++) {
        final sample = (_few[j] * 32767).round();
        out[at++] = sample > 32767
            ? 32767
            : sample < -32768
            ? -32768
            : sample;
      }
    }
    return out;
  }
}

/// Turns one rate into the other, a sample at a time.
sealed class _Step {
  /// How many samples come out when [length] go in.
  int countFor(int length);

  /// Takes [sample] and writes what comes of it to [out] from [at] on. Returns
  /// where the next goes.
  int add(double sample, Float32List out, int at);
}

final class _Same extends _Step {
  @override
  int countFor(int length) => length;

  @override
  int add(double sample, Float32List out, int at) {
    out[at] = sample;
    return at + 1;
  }
}

final class _MeanOfThree extends _Step {
  double _sum = 0;
  int _count = 0;

  @override
  int countFor(int length) => (_count + length) ~/ 3;

  @override
  int add(double sample, Float32List out, int at) {
    _sum += sample;
    if (++_count < 3) return at;
    out[at] = _sum / 3;
    _sum = 0;
    _count = 0;
    return at + 1;
  }
}

/// A windowed sinc, from which only the samples that are wanted are made.
final class _Filter extends _Step {
  _Filter(this.factor)
    : _taps = _tapsFor(factor),
      _heard = Float32List(_lengthFor(factor) * 2);

  final int factor;
  final Float64List _taps;

  /// The last samples, twice in a row: wherever the oldest is, they follow
  /// each other from there.
  final Float32List _heard;
  int _next = 0;
  int _count = 0;

  /// 63 at 48 kHz, and as long a time at other rates.
  static int _lengthFor(int factor) => factor * 21 | 1;

  /// Passes what is below 7.2 kHz. What is above 8 kHz would be heard as
  /// another sound.
  static Float64List _tapsFor(int factor) {
    final length = _lengthFor(factor);
    final cut = 7200 / (SpeechSound.sampleRate * factor);
    final taps = Float64List(length);
    var sum = 0.0;
    for (var i = 0; i < length; i++) {
      final n = i - (length - 1) / 2;
      final sinc = n == 0
          ? 2 * cut
          : math.sin(2 * math.pi * cut * n) / (math.pi * n);
      final turn = 2 * math.pi * i / (length - 1);
      final window = 0.42 - 0.5 * math.cos(turn) + 0.08 * math.cos(2 * turn);
      sum += taps[i] = sinc * window;
    }
    for (var i = 0; i < length; i++) {
      taps[i] /= sum;
    }
    return taps;
  }

  @override
  int countFor(int length) => (_count + length) ~/ factor;

  @override
  int add(double sample, Float32List out, int at) {
    final length = _taps.length;
    _heard[_next] = _heard[_next + length] = sample;
    if (++_next == length) _next = 0;
    if (++_count < factor) return at;
    _count = 0;
    var sum = 0.0;
    for (var i = 0; i < length; i++) {
      sum += _heard[_next + i] * _taps[i];
    }
    out[at] = sum;
    return at + 1;
  }
}

/// Between two samples, a straight line. Where at least two samples become
/// one, each is the mean of three first.
final class _Linear extends _Step {
  _Linear(this.rate)
    : _isSmoothed = rate >= SpeechSound.sampleRate * 2,
      assert(rate > 0, 'A sound has a rate');

  final int rate;
  final bool _isSmoothed;

  /// The sample before the last, and the last.
  double _older = 0;
  double _old = 0;

  /// The last one on the line.
  double _before = 0;

  /// Where the next sample is, after [_before], in parts of [_whole] to a
  /// sample that came. Whole numbers, so that it never drifts.
  int _at = _whole;
  bool _hasBegun = false;

  static const int _whole = SpeechSound.sampleRate;

  @override
  int countFor(int length) {
    final end = length * _whole;
    return end <= _at ? 0 : (end - _at + rate - 1) ~/ rate;
  }

  @override
  int add(double sample, Float32List out, int at) {
    if (!_hasBegun) {
      _hasBegun = true;
      _older = _old = sample;
    }
    final point = _isSmoothed ? (_older + _old + sample) / 3 : sample;
    _older = _old;
    _old = sample;
    var next = at;
    while (_at < _whole) {
      out[next++] = _before + (point - _before) * (_at / _whole);
      _at += rate;
    }
    _at -= _whole;
    _before = point;
    return next;
  }
}

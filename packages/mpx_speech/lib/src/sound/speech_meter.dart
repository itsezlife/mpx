import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpx_speech/src/sound/speech_resampler.dart';

/// Finds where somebody speaks in a sound that is still coming, by how loud it
/// is against the quietest tenth of it.
///
/// An identifier takes noise and silence for some language, and how sure it has
/// to be goes by how much speech it heard. The engine's own detector is not
/// asked: it answers only from within a run.
///
/// Sound that is equally loud all the way has no quiet part to stand out from,
/// and counts as silence.
final class SpeechMeter {
  /// How many samples are judged together: 30 ms.
  static const int frame = SpeechSound.sampleRate * 30 ~/ 1000;

  /// Louder than the quiet parts by this much is speech, in dB.
  static const double _above = 12;

  /// Nothing below this is, in dB of full scale.
  static const double _least = -55;

  /// The part of the sound that is taken for quiet.
  static const double _quietPart = 0.1;

  /// How many frames around a loud one belong to it: a word begins and ends
  /// quietly.
  static const int _around = 7;

  /// A histogram of the loudness, in steps of a quarter of a dB from -120: the
  /// quietest tenth is asked for again and again.
  static const int _steps = 481;
  final Int32List _histogram = Int32List(_steps);

  /// The loudness of each frame, as a step.
  Int16List _levels = Int16List(1024);
  int _count = 0;

  /// The loudest frame, as a step.
  int _loudest = 0;

  double _sum = 0;
  int _filled = 0;
  int _samples = 0;

  /// How many samples came.
  int get samples => _samples;

  /// How many of them are speech.
  int get speech =>
      spoken().fold(0, (sum, range) => sum + range.end - range.start);

  /// Whether nothing at all is loud enough for speech, not even as a part of a
  /// sound that is loud all the way.
  bool get isSilent => _loudest / 4 - 120 < _least;

  /// Takes the next [block] of sound at the recogniser's rate.
  void add(Int16List block) {
    _samples += block.length;
    for (var i = 0; i < block.length; i++) {
      final sample = block[i].toDouble();
      _sum += sample * sample;
      if (++_filled == frame) _close();
    }
  }

  void _close() {
    final power = _sum / (frame * 32768.0 * 32768.0);
    final level = power <= 0 ? -120.0 : 10 * math.log(power) / math.ln10;
    final step = ((level + 120) * 4).round().clamp(0, _steps - 1);
    if (_count == _levels.length) {
      _levels = Int16List(_count * 2)..setAll(0, _levels);
    }
    _levels[_count++] = step;
    _histogram[step]++;
    if (step > _loudest) _loudest = step;
    _sum = 0;
    _filled = 0;
  }

  /// A frame of this step or a higher one is loud.
  int get _bar {
    final wanted = (_count * _quietPart).floor();
    var below = 0;
    var step = 0;
    while (step < _steps - 1 && below + _histogram[step] <= wanted) {
      below += _histogram[step++];
    }
    return ((math.max(step / 4 - 120 + _above, _least) + 120) * 4).ceil();
  }

  /// The parts in which somebody speaks, in samples from the start of the
  /// sound, at most [most] samples of them, the first ones.
  List<({int start, int end})> spoken({int? most}) {
    final bar = _bar;
    final ranges = <({int start, int end})>[];
    var left = most ?? _samples;
    var from = 0;
    void close(int start, int end) {
      final length = math.min((end - start) * frame, left);
      if (length <= 0) return;
      ranges.add((start: start * frame, end: start * frame + length));
      left -= length;
    }

    int? start;
    for (var i = 0; i < _count && left > 0; i++) {
      if (_levels[i] < bar) continue;
      final begins = math.max(i - _around, 0);
      if (start != null && begins > from) {
        close(start, from);
        start = null;
      }
      start ??= begins;
      from = math.min(i + _around + 1, _count);
    }
    if (start != null) close(start, from);
    return ranges;
  }

  /// Whether nothing between the samples [from] and [to] is loud enough to be
  /// speech.
  bool isQuiet(int from, int to) {
    final bar = _bar;
    final end = math.min((to + frame - 1) ~/ frame, _count);
    for (var i = from ~/ frame; i < end; i++) {
      if (_levels[i] >= bar) return false;
    }
    return true;
  }
}

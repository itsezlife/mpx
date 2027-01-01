import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpx_speech/src/sound/speech_resampler.dart';

/// Some of a sound: the samples from [start] up to [end].
typedef SpeechSpan = ({int start, int end});

/// Tells how much of a sound is speech, and where, by how loud it is: speech
/// stands out from the quietest tenth of the sound.
///
/// It is fast and roughly right, which is what an identifier needs: speech
/// without the pauses, and how much of it there was. A steady noise has nothing
/// that stands out, so nothing in it is speech.
///
/// It takes sound at [SpeechSound.sampleRate], cut anywhere, and may be asked
/// at any time. What it said of a sound before may change with more of it.
final class SpeechMeter {
  /// Creates a meter that heard nothing yet.
  SpeechMeter();

  /// 30 ms.
  static const int _frame = SpeechSound.sampleRate * 30 ~/ 1000;

  /// How many frames around a loud one belong to it, on each side.
  static const int _margin = 7;

  /// How much louder than the quietest tenth speech is, in decibels.
  static const int _above = 12;

  /// What is quieter than this is never speech. Levels count from -100.
  static const double _least = -55;

  /// The level of each whole frame.
  final List<double> _levels = [];

  /// The frame that is not whole.
  double _sum = 0;
  int _count = 0;

  /// Hears [samples], each -1 to 1.
  void add(Float32List samples) {
    samples.forEach(_add);
  }

  /// Hears [samples] of 16 bits, as `LiveResampler` makes them.
  void addIntegers(Int16List samples) {
    for (final sample in samples) {
      _add(sample / 32768);
    }
  }

  void _add(double sample) {
    _sum += sample * sample;
    if (++_count < _frame) return;
    _levels.add(
      _sum <= 0
          ? -100
          : math.max(-100, 10 * math.log(_sum / _frame) / math.ln10),
    );
    _sum = 0;
    _count = 0;
  }

  /// Whether nothing was loud enough for speech, not even to be a part of a
  /// sound that is loud all the way.
  bool get isSilent => _levels.every((level) => level <= _least);

  /// Where somebody speaks, in order and apart from each other.
  List<SpeechSpan> get spans {
    if (_levels.isEmpty) return const [];
    final sorted = [..._levels]..sort();
    final bar = math.max(sorted[sorted.length ~/ 10] + _above, _least);
    final spans = <SpeechSpan>[];
    for (final (frame, level) in _levels.indexed) {
      if (level <= bar) continue;
      final start = math.max(0, frame - _margin) * _frame;
      final end = math.min(_levels.length, frame + _margin + 1) * _frame;
      if (spans.isNotEmpty && start <= spans.last.end) {
        spans.last = (start: spans.last.start, end: end);
      } else {
        spans.add((start: start, end: end));
      }
    }
    return spans;
  }

  /// How long somebody spoke.
  Duration get speech =>
      _timeOf(spans.fold(0, (sum, span) => sum + span.end - span.start));

  /// The speech in [sound], without what is between: all that was heard, in
  /// the pieces it came in. No more than [most] of it, from its beginning.
  Float32List speechIn(List<Float32List> sound, {Duration? most}) {
    final spans = this.spans;
    var length = spans.fold(0, (sum, span) => sum + span.end - span.start);
    if (most != null) {
      length = math.min(
        length,
        most.inMicroseconds *
            SpeechSound.sampleRate ~/
            Duration.microsecondsPerSecond,
      );
    }
    final out = Float32List(length);
    var at = 0;
    var pieceStart = 0;
    var next = 0;
    for (final piece in sound) {
      final pieceEnd = pieceStart + piece.length;
      for (; next < spans.length && at < length; next++) {
        final (:start, :end) = spans[next];
        final from = math.max(start, pieceStart);
        final to = math.min(math.min(end, pieceEnd), from + length - at);
        if (from < to) {
          out.setRange(at, at += to - from, piece, from - pieceStart);
        }
        // The rest of it is in the next piece.
        if (end > pieceEnd) break;
      }
      pieceStart = pieceEnd;
    }
    return at == length ? out : Float32List.sublistView(out, 0, at);
  }

  static Duration _timeOf(int samples) => Duration(
    microseconds:
        samples * Duration.microsecondsPerSecond ~/ SpeechSound.sampleRate,
  );
}

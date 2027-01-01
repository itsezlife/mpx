import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpx_speech/src/sound/speech_meter.dart';
import 'package:mpx_speech/src/sound/speech_resampler.dart';

/// Where a sound is broken: what is before [at] is one piece of speech, and the
/// next one begins at [next]. In a pause of the speaker they are the same; what
/// lay between them otherwise was silence, and is not kept.
typedef SoundBreak = ({int at, int next});

/// The sound of one live speech, kept for as long as somebody may have to hear
/// it again: whole numbers of 16 bits at the recogniser's rate.
///
/// Places in it are samples from its start, and stay the same whatever is
/// forgotten.
final class HeardSound {
  final List<_Piece> _pieces = [];
  final List<SoundBreak> _breaks = [];

  /// The place of the first sample that is kept.
  int get start => _start;
  int _start = 0;

  /// The place after the last one.
  int get end => _end;
  int _end = 0;

  /// How many samples are kept.
  int get length => _length;
  int _length = 0;

  /// Whether nothing comes after [end].
  bool isOver = false;

  /// Adds the next [block].
  void add(Int16List block) {
    var taken = 0;
    while (taken < block.length) {
      var piece = _pieces.lastOrNull;
      // A piece after a gap begins somewhere else.
      if (piece == null || piece.isFull || piece.end != _end) {
        _pieces.add(piece = _Piece(_end, Int16List(_Piece.most)));
      }
      final count = math.min(block.length - taken, piece.room);
      piece.samples.setRange(piece.length, piece.length + count, block, taken);
      piece.length += count;
      taken += count;
      _end += count;
      _length += count;
    }
  }

  /// The speaker paused here.
  void pause() {
    if (_end == _start || _breaks.lastOrNull?.next == _end) return;
    _breaks.add((at: _end, next: _end));
  }

  /// Forgets what is from [from] up to [to], in which nobody speaks. The sound
  /// is broken there.
  void forget(int from, int to) {
    if (to <= from) return;
    _drop(from, to);
    final before = _breaks.indexWhere((other) => other.next == from);
    if (before < 0) {
      final index = _breaks.indexWhere((other) => other.at >= from);
      _breaks.insert(index < 0 ? _breaks.length : index, (at: from, next: to));
    } else {
      _breaks[before] = (at: _breaks[before].at, next: to);
    }
  }

  /// Forgets what is before [place]; whoever hears it again begins there.
  void forgetBefore(int place) {
    if (place <= _start) return;
    _drop(_start, place);
    _breaks.removeWhere((other) => other.next <= place);
    _start = place;
  }

  void _drop(int from, int to) {
    for (var i = _pieces.length - 1; i >= 0; i--) {
      final piece = _pieces[i];
      if (piece.end <= from) break;
      if (piece.start >= to) continue;
      _pieces.replaceRange(i, i + 1, [
        ?piece.part(piece.start, from),
        ?piece.part(to, piece.end),
      ]);
      _length -= math.min(piece.end, to) - math.max(piece.start, from);
    }
  }

  /// Where speech that is heard from [place] on begins: after what was
  /// forgotten there.
  int beginning(int place) {
    for (final other in _breaks) {
      if (other.at <= place && place < other.next) return other.next;
    }
    return math.max(place, _start);
  }

  /// The first break after [place]; null when there is none.
  SoundBreak? breakAfter(int place) =>
      _breaks.where((other) => other.at > place).firstOrNull;

  /// The samples from [from] on, up to [to] and at most [most]; fewer where
  /// they are kept in two pieces, and empty where none are.
  Float32List read(int from, int to, {int most = 1 << 30}) {
    final piece = _pieceAt(from);
    if (piece == null) return Float32List(0);
    final end = math.min(math.min(piece.end, to), from + most);
    if (end <= from) return Float32List(0);
    final samples = Float32List(end - from);
    for (var i = 0, at = from - piece.start; i < samples.length; i++, at++) {
      samples[i] = piece.samples[at] / 32768;
    }
    return samples;
  }

  /// The samples of all [spans], one after the other, as far as they are kept;
  /// at most [most], the first ones.
  Float32List readAll(Iterable<SpeechSpan> spans, {int most = 1 << 30}) {
    final parts = <Float32List>[];
    var left = most;
    for (final (:start, :end) in spans) {
      var at = math.max(start, _start);
      while (at < end && left > 0) {
        final part = read(at, end, most: left);
        if (part.isEmpty) break;
        parts.add(part);
        at += part.length;
        left -= part.length;
      }
    }
    final all = Float32List(parts.fold(0, (sum, part) => sum + part.length));
    var at = 0;
    for (final part in parts) {
      all.setAll(at, part);
      at += part.length;
    }
    return all;
  }

  /// From the end: what is read is mostly what came last.
  _Piece? _pieceAt(int place) {
    for (final piece in _pieces.reversed) {
      if (place >= piece.end) return null;
      if (place >= piece.start) return piece;
    }
    return null;
  }

  /// Forgets everything; nobody hears it again.
  void clear() {
    _pieces.clear();
    _breaks.clear();
    _length = 0;
    _start = _end;
  }
}

final class _Piece {
  _Piece(this.start, this.samples, [this.length = 0]);

  /// A second.
  static const int most = SpeechSound.sampleRate;

  final int start;
  final Int16List samples;
  int length;

  int get end => start + length;
  int get room => samples.length - length;
  bool get isFull => room == 0;

  /// A copy of what is from [from] up to [to]; null when that is nothing. A
  /// view would keep the whole.
  _Piece? part(int from, int to) {
    if (from <= start && to >= end) return this;
    if (to <= from || from >= end || to <= start) return null;
    final part = samples.sublist(from - start, to - start);
    return _Piece(from, part, part.length);
  }
}

import 'package:flutter/foundation.dart';

/// What a recording records.
enum RecordKind {
  /// Sound alone.
  voice,

  /// A round video with sound.
  round,
}

/// The part of a take that is kept.
@immutable
final class RecordTrim {
  /// Creates a range; [end] is after [start].
  const RecordTrim(this.start, this.end);

  /// Where the kept part begins.
  final Duration start;

  /// Where it ends.
  final Duration end;

  /// How long it is.
  Duration get duration => end - start;

  @override
  bool operator ==(Object other) =>
      other is RecordTrim && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'RecordTrim($start - $end)';
}

/// A recording that stands in a file: what the preview shows, what a host
/// keeps while its owner is away and what is sent.
@immutable
final class RecordedTake {
  /// Creates a take.
  const RecordedTake({
    required this.path,
    required this.kind,
    required this.duration,
    this.waveform = const [],
    this.trim,
    this.viewOnce = false,
  });

  /// The most peaks a [waveform] has.
  static const int peaks = 100;

  /// The highest peak of a [waveform]; the lowest is 0.
  static const int highestPeak = 31;

  /// The file: an absolute path, or an object URL on the web.
  final String path;

  /// What was recorded.
  final RecordKind kind;

  /// How long the file is.
  final Duration duration;

  /// The loudness over the file, 0 to [highestPeak], at most [peaks] of
  /// them. Empty when there is none, as for a round video.
  final List<int> waveform;

  /// The part of the file that will be kept, or null for all of it. A take
  /// handed to a sender is cut already and has none.
  final RecordTrim? trim;

  /// Whether the receiver may open it only once.
  final bool viewOnce;

  /// How long the kept part is.
  Duration get keptDuration => trim?.duration ?? duration;

  /// This take with [trim] in place of its own; null keeps all of it.
  RecordedTake withTrim(RecordTrim? trim) => RecordedTake(
    path: path,
    kind: kind,
    duration: duration,
    waveform: waveform,
    trim: trim,
    viewOnce: viewOnce,
  );

  /// This take, to be opened once or freely.
  RecordedTake withViewOnce({required bool viewOnce}) => RecordedTake(
    path: path,
    kind: kind,
    duration: duration,
    waveform: waveform,
    trim: trim,
    viewOnce: viewOnce,
  );

  @override
  bool operator ==(Object other) =>
      other is RecordedTake &&
      other.path == path &&
      other.kind == kind &&
      other.duration == duration &&
      listEquals(other.waveform, waveform) &&
      other.trim == trim &&
      other.viewOnce == viewOnce;

  @override
  int get hashCode => Object.hash(
    path,
    kind,
    duration,
    Object.hashAll(waveform),
    trim,
    viewOnce,
  );

  @override
  String toString() =>
      'RecordedTake(${kind.name}, $duration, trim: $trim, '
      'viewOnce: $viewOnce)';
}

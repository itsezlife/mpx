import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/recording/record_phase.dart';

/// How the take of a preview is being heard.
@immutable
final class RecordPlayback {
  /// Creates a playback; without arguments it stands at the start.
  const RecordPlayback({
    this.isPlaying = false,
    this.position = Duration.zero,
    this.refusal,
  });

  /// Whether it plays. True from the play on, also while the sound is still
  /// being given.
  final bool isPlaying;

  /// Where it stands in the whole take, always inside the kept part.
  final Duration position;

  /// Why the last play did not happen, or ended before its time; null once it
  /// is played again.
  final RecordRefusal? refusal;

  @override
  bool operator ==(Object other) =>
      other is RecordPlayback &&
      other.isPlaying == isPlaying &&
      other.position == position &&
      other.refusal == refusal;

  @override
  int get hashCode => Object.hash(isPlaying, position, refusal);

  @override
  String toString() =>
      'RecordPlayback(${isPlaying ? 'playing' : 'paused'} at $position'
      '${refusal == null ? '' : ', $refusal'})';
}

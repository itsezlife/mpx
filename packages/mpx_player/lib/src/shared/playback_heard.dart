import 'package:flutter/foundation.dart';
import 'package:mpx_player/src/player/player_state.dart';
import 'package:mpx_player/src/shared/playback_item.dart';

/// What was heard of an item, in the item's own time.
@immutable
final class PlaybackHeard {
  /// Creates a report of [ranges], in the order they were heard.
  PlaybackHeard(this.item, List<PlayerTimeRange> ranges)
    : ranges = List.unmodifiable(ranges);

  /// The item.
  final PlaybackItem item;

  /// The stretches heard, in the order they were: a seek or a pause starts
  /// another, and one place may be in several.
  final List<PlayerTimeRange> ranges;

  /// The parts of the item that were heard, from its beginning on, none twice.
  List<PlayerTimeRange> get merged {
    final merged = <PlayerTimeRange>[];
    for (final range in [
      ...ranges,
    ]..sort((a, b) => a.start.compareTo(b.start))) {
      final last = merged.lastOrNull;
      if (last == null || range.start > last.end) {
        merged.add(range);
      } else if (range.end > last.end) {
        merged.last = PlayerTimeRange(last.start, range.end);
      }
    }
    return merged;
  }

  /// How much of the item was heard, a place heard twice counting once.
  Duration get total => merged.fold(
    Duration.zero,
    (total, range) => total + (range.end - range.start),
  );

  @override
  bool operator ==(Object other) =>
      other is PlaybackHeard &&
      other.item == item &&
      listEquals(other.ranges, ranges);

  @override
  int get hashCode => Object.hash(item, Object.hashAll(ranges));

  @override
  String toString() => 'PlaybackHeard(${item.key}, $ranges)';
}

/// The seam a shared player reports through what was heard of an item, for a
/// host that counts plays.
///
/// It hears of an item as it leaves, ends, or was silent for a while, by the
/// `PlaybackReportRule`; of every kind, so the host picks those it counts.
///
/// Fake and contract suite: `FakePlaybackHeardSink`,
/// `PlaybackHeardSinkContract` in `testing.dart`.
abstract interface class PlaybackHeardSink {
  /// [heard] is all of one play. The same item played again is another.
  void heard(PlaybackHeard heard);
}

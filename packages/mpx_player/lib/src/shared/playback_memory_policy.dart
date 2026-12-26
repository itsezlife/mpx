import 'package:flutter/foundation.dart';
import 'package:mpx_player/src/shared/shared_player_policy.dart';

/// The speeds a slot plays at.
@immutable
final class PlaybackSpeeds {
  /// Creates speeds.
  const PlaybackSpeeds({
    this.offered = const [0.5, 1, 1.5, 2],
    this.slowest = 0.5,
    this.fastest = 2.5,
    this.step = 0.1,
    this.snaps = const [],
    this.snapsWithin = 0.05,
    this.other = 1.5,
    this.from = const {},
  });

  /// Those a menu offers.
  final List<double> offered;

  /// The slowest.
  final double slowest;

  /// The fastest.
  final double fastest;

  /// What a speed is rounded to.
  final double step;

  /// Those a slider holds on to; see [snap].
  final List<double> snaps;

  /// How near to one of [snaps] a slider has to come.
  final double snapsWithin;

  /// The speed a control that only turns "faster" on and off starts with
  /// (`PlaybackSlot.otherSpeed`).
  final double other;

  /// How long an item of a slot has to be to take a speed; any length does
  /// when not set.
  final Map<PlaybackSlotKind, Duration> from;

  /// [speed] as it is played: rounded, and between the slowest and fastest.
  double round(double speed) {
    // By the steps in one, so that a tenth comes out as written.
    final steps = 1 / step;
    return ((speed * steps).round() / steps).clamp(slowest, fastest).toDouble();
  }

  /// [speed] as a slider shows it: the one of [snaps] it is near to, or itself.
  double snap(double speed) => snaps.firstWhere(
    (snap) => (snap - speed).abs() <= snapsWithin,
    orElse: () => speed,
  );

  /// Whether an item of [duration] in [slot] takes a speed, and so whether a
  /// speed control is of use. Null is a length nobody knows yet.
  bool appliesTo(PlaybackSlotKind slot, Duration? duration) =>
      switch (from[slot]) {
        null => true,
        final from => duration != null && duration >= from,
      };
}

/// When the position of an item is kept.
enum PlaybackKeeping {
  /// Every so often while it plays, and as it pauses or leaves.
  asItPlays,

  /// Only as another item takes its slot. It is used once.
  whenReplaced,
}

/// Which places of an item are kept, to go on from there another time.
@immutable
final class PlaybackPositionRule {
  /// Creates a rule for items of [from] and longer.
  const PlaybackPositionRule({
    required this.from,
    this.under = 1,
    this.after = Duration.zero,
    this.before = Duration.zero,
    this.keeping = PlaybackKeeping.asItPlays,
    this.every = const Duration(seconds: 1),
  });

  /// How long an item has to be.
  final Duration from;

  /// The share of the item a place has to be under.
  final double under;

  /// How far from the beginning a place has to be.
  final Duration after;

  /// How far from the end a place has to be.
  final Duration before;

  /// When it is kept.
  final PlaybackKeeping keeping;

  /// How often it is kept while the item plays.
  final Duration every;

  /// Whether [position] of an item of [duration] is worth keeping, or going on
  /// from.
  bool keeps(Duration position, Duration duration) =>
      duration >= from &&
      position > Duration.zero &&
      position >= after &&
      position <= duration - before &&
      position < duration * under;
}

/// When a player reports what was heard of an item.
@immutable
final class PlaybackReportRule {
  /// Creates a rule.
  const PlaybackReportRule({
    this.atLeast = const Duration(seconds: 3),
    this.afterSilence = const Duration(seconds: 60),
  });

  /// How much of it has to be heard.
  final Duration atLeast;

  /// How long an item that stays has to be silent.
  final Duration afterSilence;
}

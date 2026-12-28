import 'package:flutter/foundation.dart';
import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/shared_player_policy.dart';

/// The speeds a slot was left with.
@immutable
final class PlaybackKeptSpeed {
  /// Creates the speeds.
  const PlaybackKeptSpeed(this.speed, {this.other});

  /// The one chosen last.
  final double speed;

  /// The one chosen last that is not 1; null when there was none.
  final double? other;

  @override
  bool operator ==(Object other) =>
      other is PlaybackKeptSpeed &&
      other.speed == speed &&
      other.other == this.other;

  @override
  int get hashCode => Object.hash(speed, other);

  @override
  String toString() => 'PlaybackKeptSpeed($speed, other: $other)';
}

/// The seam through which a shared player remembers over a restart: a speed
/// per slot, and how far long items got.
///
/// It is asked in the call that plays an item, so it answers at once: a host
/// reads what it saved before it makes the player, and writes behind. The
/// player keeps a place every second or so while something long plays, and
/// forgets it at the end, so there are few.
///
/// Fake and contract suite: `FakePlaybackStore`, `PlaybackStoreContract` in
/// `testing.dart`.
abstract interface class PlaybackStore {
  /// The speeds [slot] was left with, or null before any was chosen.
  PlaybackKeptSpeed? speedOf(PlaybackSlotKind slot);

  /// Keeps the speeds of [slot].
  void keepSpeed(PlaybackSlotKind slot, PlaybackKeptSpeed speed);

  /// Where the item named [key] was left, or null.
  Duration? positionOf(PlaybackItemKey key);

  /// Keeps where the item named [key] is.
  void keepPosition(PlaybackItemKey key, Duration position);

  /// Forgets where the item named [key] was left.
  void forgetPosition(PlaybackItemKey key);
}

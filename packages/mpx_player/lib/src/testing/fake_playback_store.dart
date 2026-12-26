import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/playback_store.dart';
import 'package:mpx_player/src/shared/shared_player_policy.dart';

/// A [PlaybackStore] in memory.
final class FakePlaybackStore implements PlaybackStore {
  /// Creates an empty store.
  FakePlaybackStore();

  /// Creates the store of the next start, with what [other] kept.
  FakePlaybackStore.after(FakePlaybackStore other) {
    speeds.addAll(other.speeds);
    positions.addAll(other.positions);
  }

  /// The speeds kept.
  final Map<PlaybackSlotKind, PlaybackKeptSpeed> speeds = {};

  /// The places kept.
  final Map<PlaybackItemKey, Duration> positions = {};

  @override
  PlaybackKeptSpeed? speedOf(PlaybackSlotKind slot) => speeds[slot];

  @override
  void keepSpeed(PlaybackSlotKind slot, PlaybackKeptSpeed speed) =>
      speeds[slot] = speed;

  @override
  Duration? positionOf(PlaybackItemKey key) => positions[key];

  @override
  void keepPosition(PlaybackItemKey key, Duration position) =>
      positions[key] = position;

  @override
  void forgetPosition(PlaybackItemKey key) => positions.remove(key);
}

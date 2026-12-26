import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// Names one item among all a shared player can play: two items may play the
/// same media.
@immutable
final class PlaybackItemKey {
  /// Names the item [id] of [owner].
  const PlaybackItemKey(this.owner, this.id);

  /// Where the item was played from, an account's part included: what the
  /// host leaves with `SharedPlayer.leaveOwner`.
  final String owner;

  /// The item, unique within [owner].
  final String id;

  @override
  bool operator ==(Object other) =>
      other is PlaybackItemKey && other.owner == owner && other.id == id;

  @override
  int get hashCode => Object.hash(owner, id);

  @override
  String toString() => 'PlaybackItemKey($owner, $id)';
}

/// Something a shared player plays.
@immutable
final class PlaybackItem {
  /// Creates an item of [kind], whose bytes are [media] and a [mimeType] file.
  const PlaybackItem({
    required this.key,
    required this.kind,
    required this.media,
    required this.mimeType,
    this.duration,
    this.needsWhole = false,
    this.isListened = false,
  }) : assert(
         kind == SoundKind.voiceMessage ||
             kind == SoundKind.roundMessage ||
             kind == SoundKind.music,
         'A slot plays a voice, a round video or music.',
       );

  /// Its name. Items are equal when their names are.
  final PlaybackItemKey key;

  /// What it is: a voice, a round video or music. It picks the slot and the
  /// claim.
  final SoundKind kind;

  /// Its bytes.
  final MediaKey media;

  /// The MIME type of its bytes, which picks what plays it.
  final String mimeType;

  /// How long it is, as far as the host knows; the player's own measure
  /// replaces it.
  final Duration? duration;

  /// Whether it plays only once it is here whole, also where its kind is
  /// streamed (`SharedPlayerPolicy.needsWhole`).
  final bool needsWhole;

  /// Whether its user need not hear it any more: they listened to it, or made
  /// it. A queue may pass it over (`PlaybackQueueRules.listened`).
  final bool isListened;

  @override
  bool operator ==(Object other) => other is PlaybackItem && other.key == key;

  @override
  int get hashCode => key.hashCode;

  @override
  String toString() => 'PlaybackItem($key, ${kind.name})';
}

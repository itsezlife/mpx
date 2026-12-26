import 'package:flutter/foundation.dart';
import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/playback_queue_policy.dart';

/// A queue's question to its source: the items next to one, on one side.
@immutable
final class PlaybackPageRequest {
  /// Creates a request.
  const PlaybackPageRequest({
    required this.towards,
    required this.limit,
    this.from,
    this.onlyAtHand = false,
  });

  /// The item to start after, which is not part of the answer. Null for the
  /// end of the list opposite to [towards].
  final PlaybackItemKey? from;

  /// The end of the list the answer leads to.
  final PlaybackEnd towards;

  /// The most items to answer with.
  final int limit;

  /// Whether to answer with what is here, without asking a server.
  final bool onlyAtHand;

  @override
  String toString() =>
      'PlaybackPageRequest(${from?.id} to ${towards.name}, $limit'
      '${onlyAtHand ? ', at hand' : ''})';
}

/// A source's answer to a [PlaybackPageRequest].
@immutable
final class PlaybackPage {
  /// Creates an answer.
  const PlaybackPage(this.items, {required this.isEnd});

  /// The items, oldest first, with none missing between them and the item
  /// asked from.
  final List<PlaybackItem> items;

  /// Whether the list has nothing beyond them. False while the source cannot
  /// tell.
  final bool isEnd;
}

/// Something that happened to the list of a [PlaybackQueueSource].
@immutable
sealed class PlaybackSourceChange {
  const PlaybackSourceChange();

  /// See [PlaybackSourceChange$Put].
  const factory PlaybackSourceChange.put(PlaybackItem item) =
      PlaybackSourceChange$Put;

  /// See [PlaybackSourceChange$Removed].
  const factory PlaybackSourceChange.removed(PlaybackItemKey key) =
      PlaybackSourceChange$Removed;
}

/// An item came, or one that was there is not as it was.
final class PlaybackSourceChange$Put extends PlaybackSourceChange {
  /// Creates the change.
  const PlaybackSourceChange$Put(this.item);

  /// The item as it is now.
  final PlaybackItem item;

  @override
  String toString() => 'PlaybackSourceChange.put($item)';
}

/// An item is gone.
final class PlaybackSourceChange$Removed extends PlaybackSourceChange {
  /// Creates the change.
  const PlaybackSourceChange$Removed(this.key);

  /// Its name.
  final PlaybackItemKey key;

  @override
  String toString() => 'PlaybackSourceChange.removed($key)';
}

/// Hears what happens to a source's list.
typedef PlaybackSourceListener = void Function(PlaybackSourceChange change);

/// The seam a host fills to give a queue its items: one list in time order,
/// from which a `PlaybackSourceQueue` takes the part around its item.
///
/// It holds only what the queue is of (voices and round videos together, or
/// music) and nothing that must not play by itself. It is tied to no screen:
/// a queue may ask it for as long as something plays.
///
/// Fake and contract suite: `FakePlaybackQueueSource`,
/// `PlaybackQueueSourceContract` in `testing.dart`.
abstract interface class PlaybackQueueSource {
  /// Answers [request]. An item the list no longer has is answered as if it
  /// were still in its place, or with no items. A source that could not ask
  /// completes with an error.
  Future<PlaybackPage> page(PlaybackPageRequest request);

  /// Negative when [a] is older than [b], positive when it is newer. It
  /// answers for every item the source ever gave.
  int compare(PlaybackItem a, PlaybackItem b);

  /// Tells [listener] of each change from now on, as it happens.
  void addListener(PlaybackSourceListener listener);

  /// Tells [listener] no more.
  void removeListener(PlaybackSourceListener listener);
}

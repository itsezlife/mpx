import 'package:flutter/foundation.dart';
import 'package:mpx_player/src/shared/playback_item.dart';

/// What a slot repeats.
enum PlaybackRepeat {
  /// Nothing.
  off,

  /// Its queue.
  all,

  /// Its item.
  one,
}

/// Why a slot asks its queue for another item.
enum PlaybackStep {
  /// The item reached its end.
  ended,

  /// The user asked for the next.
  next,

  /// The user asked for the one before.
  previous,
}

/// A slot's question to its queue.
@immutable
final class PlaybackMove {
  /// Creates a question.
  const PlaybackMove(
    this.step, {
    this.repeat = PlaybackRepeat.off,
    this.position = Duration.zero,
  });

  /// Why it asks.
  final PlaybackStep step;

  /// What it repeats.
  final PlaybackRepeat repeat;

  /// How far its item got.
  final Duration position;
}

/// What a slot plays after its item. It is tied to no screen: the slot keeps
/// it for as long as it plays from it.
///
/// Its listeners are called when an item came or went, which may be the slot's
/// own: an item the queue no longer [contains] leaves the slot.
abstract interface class PlaybackQueue implements Listenable {
  /// Whether the item named [key] is still there.
  bool contains(PlaybackItemKey key);

  /// The item [move] leads to from the one named [from], or null for none. The
  /// same item starts over.
  PlaybackItem? neighbour(PlaybackItemKey from, PlaybackMove move);
}

/// A queue of items the host lists, played in their order.
final class PlaybackList extends ChangeNotifier implements PlaybackQueue {
  /// Creates a queue of [items].
  PlaybackList(Iterable<PlaybackItem> items) : _items = List.of(items);

  List<PlaybackItem> _items;

  /// The items, in order.
  List<PlaybackItem> get items => List.unmodifiable(_items);

  set items(List<PlaybackItem> value) {
    _items = List.of(value);
    notifyListeners();
  }

  @override
  bool contains(PlaybackItemKey key) => _items.any((item) => item.key == key);

  @override
  PlaybackItem? neighbour(PlaybackItemKey from, PlaybackMove move) {
    final at = _items.indexWhere((item) => item.key == from);
    if (at < 0) return null;
    if (move.step == PlaybackStep.ended && move.repeat == PlaybackRepeat.one) {
      return _items[at];
    }
    final to = move.step == PlaybackStep.previous ? at - 1 : at + 1;
    if (to >= 0 && to < _items.length) return _items[to];
    return move.repeat == PlaybackRepeat.all
        ? _items[to % _items.length]
        : null;
  }
}

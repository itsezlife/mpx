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

/// The order a slot goes through its queue in.
enum PlaybackOrder {
  /// The queue's own.
  normal,

  /// The other way round.
  reversed,

  /// One drawn at random.
  shuffled,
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
    this.order = PlaybackOrder.normal,
    this.repeat = PlaybackRepeat.off,
    this.position = Duration.zero,
  });

  /// Why it asks.
  final PlaybackStep step;

  /// The order it goes in.
  final PlaybackOrder order;

  /// What it repeats.
  final PlaybackRepeat repeat;

  /// How far its item got.
  final Duration position;
}

/// What a slot plays after its item. It is tied to no screen: the slot keeps
/// it for as long as it plays from it.
///
/// Its listeners are called when an item came or went, which may be the slot's
/// own: an item the queue no longer [contains] leaves the slot. They are called
/// too when what it [awaits] came, or will not.
abstract interface class PlaybackQueue implements Listenable {
  /// Whether the item named [key] is still there.
  bool contains(PlaybackItemKey key);

  /// The item [move] leads to from the one named [from], or null for none. The
  /// same item starts over.
  PlaybackItem? neighbour(PlaybackItemKey from, PlaybackMove move);

  /// Whether [neighbour] has no answer yet and will have one: it is being
  /// fetched. A slot at the end of its item waits for it.
  bool awaits(PlaybackItemKey from, PlaybackMove move);

  /// The slot has [item] now, or goes on from it in another [order] or with
  /// another [repeat]: what comes next can be fetched. Tells its listeners
  /// nothing before it returns.
  void follow(
    PlaybackItem item, {
    PlaybackOrder order = PlaybackOrder.normal,
    PlaybackRepeat repeat = PlaybackRepeat.off,
  });
}

/// A queue of items the host lists, played in their order whatever order the
/// slot is in.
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

  @override
  bool awaits(PlaybackItemKey from, PlaybackMove move) => false;

  @override
  void follow(
    PlaybackItem item, {
    PlaybackOrder order = PlaybackOrder.normal,
    PlaybackRepeat repeat = PlaybackRepeat.off,
  }) {}
}

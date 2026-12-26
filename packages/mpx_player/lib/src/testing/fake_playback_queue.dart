import 'package:flutter/foundation.dart';
import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/playback_queue.dart';

/// A [PlaybackQueue] over a list a test changes, which can also be waited for.
///
/// It goes through its items as a [PlaybackList] does. An item a slot follows
/// it from joins the list if it is not there: before the others.
final class FakePlaybackQueue extends ChangeNotifier implements PlaybackQueue {
  /// Creates a queue of [items].
  FakePlaybackQueue([Iterable<PlaybackItem> items = const []])
    : _list = PlaybackList(items);

  final PlaybackList _list;

  /// Whether what comes after its last item is still being fetched.
  bool isAwaited = false;

  /// What the slot followed, oldest first.
  final List<({PlaybackItem item, PlaybackOrder order, PlaybackRepeat repeat})>
  followed = [];

  /// The items, in order. Setting them tells the listeners.
  List<PlaybackItem> get items => _list.items;

  set items(List<PlaybackItem> value) {
    _list.items = value;
    notifyListeners();
  }

  /// Puts [item] alone after the one the slot has, or nothing for null, without
  /// a word.
  set next(PlaybackItem? item) =>
      _list.items = [?followed.lastOrNull?.item, ?item];

  /// What was awaited came: [item], or nothing for null.
  void come(PlaybackItem? item) {
    next = item;
    isAwaited = false;
    notifyListeners();
  }

  @override
  bool contains(PlaybackItemKey key) => _list.contains(key);

  @override
  PlaybackItem? neighbour(PlaybackItemKey from, PlaybackMove move) =>
      _list.neighbour(from, move);

  @override
  bool awaits(PlaybackItemKey from, PlaybackMove move) =>
      isAwaited &&
      contains(from) &&
      move.step != PlaybackStep.previous &&
      neighbour(from, move) == null;

  @override
  void follow(
    PlaybackItem item, {
    PlaybackOrder order = PlaybackOrder.normal,
    PlaybackRepeat repeat = PlaybackRepeat.off,
  }) {
    if (!contains(item.key)) _list.items = [item, ..._list.items];
    followed.add((item: item, order: order, repeat: repeat));
  }

  @override
  void dispose() {
    _list.dispose();
    super.dispose();
  }
}

import 'dart:async';

import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/playback_queue_policy.dart';
import 'package:mpx_player/src/shared/playback_queue_source.dart';

/// A [PlaybackQueueSource] over a list a test changes.
final class FakePlaybackQueueSource implements PlaybackQueueSource {
  /// Creates a source of [items], oldest first, of which those named in
  /// [atHand] are here without a server; all of them when it is null.
  FakePlaybackQueueSource(Iterable<PlaybackItem> items, {this.atHand})
    : _items = List.of(items) {
    _items.forEach(_rank);
  }

  final List<PlaybackItem> _items;
  final Map<PlaybackItemKey, int> _ranks = {};
  final List<PlaybackSourceListener> _listeners = [];

  /// The items that are here without a server; null for all of them.
  Set<PlaybackItemKey>? atHand;

  /// Every question asked, oldest first.
  final List<PlaybackPageRequest> requests = [];

  /// What the next question fails with; used up by it.
  Exception? failNext;

  /// What the next question is answered with, whatever it asks; used up by it.
  PlaybackPage? answerNext;

  Completer<void>? _gate;

  /// The items, oldest first. Setting them tells nobody.
  List<PlaybackItem> get items => List.unmodifiable(_items);

  set items(List<PlaybackItem> value) {
    _items
      ..clear()
      ..addAll(value);
    _items.forEach(_rank);
  }

  /// Whether someone hears the changes.
  bool get isHeard => _listeners.isNotEmpty;

  /// Lets no question be answered until [letGo].
  void hold() => _gate ??= Completer();

  /// Answers what [hold] kept, with the list as it was when it was asked.
  void letGo() {
    _gate?.complete();
    _gate = null;
  }

  @override
  Future<PlaybackPage> page(PlaybackPageRequest request) async {
    requests.add(request);
    final error = failNext;
    failNext = null;
    final page = answerNext ?? _answer(request);
    answerNext = null;
    await _gate?.future;
    if (error != null) throw error;
    return page;
  }

  PlaybackPage _answer(PlaybackPageRequest request) {
    final from = _ranks[request.from];
    final isNewer = request.towards == PlaybackEnd.newest;
    final beyond = [
      for (final item in _items)
        if (from == null ||
            (isNewer ? _ranks[item.key]! > from : _ranks[item.key]! < from))
          item,
    ];
    final nearest = isNewer ? beyond : beyond.reversed.toList();
    var found = nearest.take(request.limit).toList();
    if (atHand case final here? when request.onlyAtHand) {
      found = found.takeWhile((item) => here.contains(item.key)).toList();
    }
    return PlaybackPage(
      isNewer ? found : found.reversed.toList(),
      isEnd: found.length == beyond.length,
    );
  }

  int _rank(PlaybackItem item) =>
      _ranks.putIfAbsent(item.key, () => _ranks.length);

  @override
  int compare(PlaybackItem a, PlaybackItem b) =>
      _ranks[a.key]!.compareTo(_ranks[b.key]!);

  /// Puts [item] at the newest end, or in the place of the one of its name.
  void put(PlaybackItem item) {
    final at = _items.indexOf(item);
    at < 0 ? _items.add(item) : _items[at] = item;
    _rank(item);
    tell(PlaybackSourceChange.put(item));
  }

  /// Takes the item named [key] away.
  void remove(PlaybackItemKey key) {
    _items.removeWhere((item) => item.key == key);
    tell(PlaybackSourceChange.removed(key));
  }

  /// Tells of [change] without changing the items.
  void tell(PlaybackSourceChange change) {
    for (final listener in [..._listeners]) {
      listener(change);
    }
  }

  @override
  void addListener(PlaybackSourceListener listener) => _listeners.add(listener);

  @override
  void removeListener(PlaybackSourceListener listener) =>
      _listeners.remove(listener);
}

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/player/player_op.dart';
import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/playback_queue.dart';
import 'package:mpx_player/src/shared/playback_queue_policy.dart';
import 'package:mpx_player/src/shared/playback_queue_source.dart';
import 'package:mpx_player/src/shared/shared_player_policy.dart';

/// What a queue knows of the list beyond one side of what it holds.
enum PlaybackSide {
  /// There may be more.
  open,

  /// More is being asked for.
  loading,

  /// There is no more, or none that is to be had.
  end,

  /// The source could not say. It is asked again with the next item, or by
  /// [PlaybackSourceQueue.loadMore].
  failed,
}

/// A queue over a [PlaybackQueueSource]: it holds the part of the source's
/// list around its item, asks for more as an end of that part comes near, and
/// says what is next by the rules of a [PlaybackQueuePolicy].
final class PlaybackSourceQueue extends ChangeNotifier
    implements PlaybackQueue {
  /// Creates a queue over [_source].
  PlaybackSourceQueue(
    this._source, {
    this.policy = const PlaybackQueuePolicy(),
    this.start = PlaybackStart.pressed,
    this.isLooped = false,
    Random? random,
  }) : _random = random ?? Random();

  final PlaybackQueueSource _source;
  final Random _random;

  /// Its rules.
  final PlaybackQueuePolicy policy;

  /// How it was started.
  final PlaybackStart start;

  /// Whether its list goes round whatever the slot repeats.
  final bool isLooped;

  PlaybackQueueRules _rules = const PlaybackQueueRules();

  /// The part of the list the item is in.
  _Stretch _here = _Stretch([]);

  /// The part at the end of the list a queue that goes round comes to next,
  /// or came from; null while [_here] is all it needs.
  _Stretch? _there;

  /// The item the slot has.
  PlaybackItemKey? _at;
  PlaybackRepeat _repeat = PlaybackRepeat.off;

  PlaybackOrder _order = PlaybackOrder.normal;

  /// The order drawn, while it is shuffled.
  _Draw? _draw;

  /// What the slot had from this queue.
  final Set<PlaybackItemKey> _played = {};

  /// The items it holds around its item, oldest first.
  List<PlaybackItem> get items => List.unmodifiable(_here.items);

  /// What lies beyond the [items] at [end].
  PlaybackSide sideOf(PlaybackEnd end) => _here.edges[end]!.state;

  /// Takes one more page at [end], for a list that is scrolled there.
  void loadMore(PlaybackEnd end) {
    final edge = _here.edges[end]!;
    if (edge.state == PlaybackSide.failed) edge.state = PlaybackSide.open;
    unawaited(_load(_here, end));
  }

  @override
  bool contains(PlaybackItemKey key) => _partOf(key) != null;

  _Stretch? _partOf(PlaybackItemKey key) =>
      [_here, ?_there].where((part) => part.indexOf(key) >= 0).firstOrNull;

  @override
  PlaybackItem? neighbour(PlaybackItemKey from, PlaybackMove move) =>
      _find(from, move).item;

  @override
  bool awaits(PlaybackItemKey from, PlaybackMove move) {
    final (:item, :missing) = _find(from, move);
    if (item != null || missing == null) return false;
    final (:part, :end) = missing;
    final asked = part ?? _startFrom(end.opposite);
    unawaited(_load(asked, end));
    return asked.edges[end]!.state == PlaybackSide.loading;
  }

  /// What [move] leads to, or the side of a part where it is missing.
  _Found _find(PlaybackItemKey from, PlaybackMove move) {
    final part = _partOf(from);
    if (part == null) return _nothing;
    final at = part.indexOf(from);
    if (_isItself(move)) return (item: part.items[at], missing: null);
    if (move.step == PlaybackStep.ended && !_rules.goesOn) return _nothing;
    if (_draw case final draw? when move.order == PlaybackOrder.shuffled) {
      return _walkDraw(draw, from, move);
    }
    return _walk((part, at), _towards(move), wraps: _wraps(move));
  }

  /// The first item from [place] on that plays.
  _Found _walk(
    (_Stretch, int) place,
    PlaybackEnd towards, {
    required bool wraps,
  }) {
    var (part, at) = place;
    final count = _here.items.length + (_there?.items.length ?? 0);
    for (var passed = 0; passed < count; passed++) {
      at += towards == PlaybackEnd.newest ? 1 : -1;
      if (at < 0 || at >= part.items.length) {
        if (!part.isAt(towards)) {
          return (item: null, missing: (part: part, end: towards));
        }
        if (!wraps) return _nothing;
        final far = _partAt(towards.opposite);
        if (far == null || far.items.isEmpty) {
          return (item: null, missing: (part: far, end: towards));
        }
        part = far;
        at = towards == PlaybackEnd.newest ? 0 : far.items.length - 1;
      }
      final item = part.items[at];
      if (_plays(item)) return (item: item, missing: null);
      if (_listened == PlaybackListened.endsAt) return _nothing;
    }
    return _nothing;
  }

  /// The first item from the one named [from] on, in the order drawn, that
  /// plays.
  _Found _walkDraw(_Draw draw, PlaybackItemKey from, PlaybackMove move) {
    final isBack = move.step == PlaybackStep.previous;
    final wraps = _wraps(move);
    PlaybackItemKey? key = from;
    for (var passed = 0; passed < _here.items.length; passed++) {
      key = draw.beside(key!, isBack: isBack, wraps: wraps);
      if (key == null) break;
      final item = _here.items[_here.indexOf(key)];
      if (_plays(item)) return (item: item, missing: null);
      if (_listened == PlaybackListened.endsAt) return _nothing;
    }
    if (isBack) return _nothing;
    final open = _openEnds.firstOrNull;
    return open == null
        ? _nothing
        : (item: null, missing: (part: _here, end: open));
  }

  /// The sides from which a shuffled queue still draws more.
  Iterable<PlaybackEnd> get _openEnds =>
      _here.items.length >= _rules.shuffle.reach
      ? const []
      : PlaybackEnd.values.where(
          (end) => switch (_here.edges[end]!.state) {
            PlaybackSide.open || PlaybackSide.loading => true,
            PlaybackSide.end || PlaybackSide.failed => false,
          },
        );

  PlaybackListened get _listened =>
      _rules.listened[start] ?? PlaybackListened.plays;

  bool _plays(PlaybackItem item) =>
      _listened == PlaybackListened.plays ||
      !item.isListened ||
      _played.contains(item.key);

  /// The part that begins at [end] of the list, if it holds one.
  _Stretch? _partAt(PlaybackEnd end) =>
      [_here, ?_there].where((part) => part.isAt(end)).firstOrNull;

  /// Makes the part that begins at [end] of the list.
  _Stretch _startFrom(PlaybackEnd end) {
    final part = _Stretch([]);
    part.edges[end]!.state = PlaybackSide.end;
    return _there = part;
  }

  bool _wraps(PlaybackMove move) =>
      _goesRound(move.repeat) ||
      (_rules.wrapsWhenAsked && move.step != PlaybackStep.ended);

  bool _goesRound(PlaybackRepeat repeat) =>
      isLooped || repeat == PlaybackRepeat.all;

  bool _isItself(PlaybackMove move) => switch (move.step) {
    PlaybackStep.ended => move.repeat == PlaybackRepeat.one,
    PlaybackStep.next => false,
    PlaybackStep.previous => switch (_rules.restartsPast) {
      null => false,
      final past => move.position > past,
    },
  };

  static const _Found _nothing = (item: null, missing: null);

  PlaybackEnd _towards(PlaybackMove move) {
    final goesBack =
        (move.step == PlaybackStep.previous) !=
        (move.order == PlaybackOrder.reversed);
    return goesBack ? _rules.next.opposite : _rules.next;
  }

  @override
  void follow(
    PlaybackItem item, {
    PlaybackOrder order = PlaybackOrder.normal,
    PlaybackRepeat repeat = PlaybackRepeat.off,
  }) {
    _rules = policy.of(PlaybackSlotKind.of(item.kind));
    _at = item.key;
    _played.add(item.key);
    _repeat = repeat;
    _order = order;
    final part = _isStale ? null : _partOf(item.key);
    _isStale = false;
    if (part == null) {
      _here = _Stretch([item]);
      _there = null;
      _draw = null;
    } else if (!identical(part, _here)) {
      _there = _here;
      _here = part;
    }
    for (final part in [_here, ?_there]) {
      for (final edge in part.edges.values) {
        if (edge.state == PlaybackSide.failed) edge.state = PlaybackSide.open;
      }
    }
    if (order == PlaybackOrder.shuffled) {
      (_draw ??= _Draw(_random, _rules.shuffle)).follow(item.key);
      _drawMore();
    } else {
      _draw = null;
    }
    _fill();
  }

  /// Draws the items that are not drawn yet.
  void _drawMore() => _draw?.take(_here.items.map((item) => item.key));

  // --- Its source ---

  /// How often the list changed.
  int _changes = 0;

  /// Whether changes were missed since the window was made.
  bool _isStale = false;

  @override
  void addListener(VoidCallback listener) {
    if (!hasListeners) _source.addListener(_changed);
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    final wasHeard = hasListeners;
    super.removeListener(listener);
    if (!wasHeard || hasListeners) return;
    _source.removeListener(_changed);
    _isStale = true;
  }

  void _changed(PlaybackSourceChange change) {
    _changes++;
    final parts = [_here, ?_there];
    switch (change) {
      case PlaybackSourceChange$Removed(:final key):
        for (final part in parts) {
          part.items.removeWhere((item) => item.key == key);
        }
        _draw?.remove(key);
      case PlaybackSourceChange$Put(:final item):
        final has = _partOf(item.key);
        if (has != null) {
          has.items[has.indexOf(item.key)] = item;
        } else {
          parts.any((part) => part.take(item, _source.compare));
          _drawMore();
        }
    }
    _fill();
    notifyListeners();
  }

  // --- Its window ---

  /// Asks for more where fewer items than the margin are left.
  void _fill() {
    final at = switch (_at) {
      null => -1,
      final key => _here.indexOf(key),
    };
    if (at < 0) return;
    if (_order == PlaybackOrder.shuffled) {
      // Both sides count towards the reach.
      if (_here.edges.values.any(
        (edge) => edge.state == PlaybackSide.loading,
      )) {
        return;
      }
      for (final end in [..._openEnds]) {
        unawaited(_load(_here, end));
      }
      return;
    }
    for (final end in PlaybackEnd.values) {
      if (_leftOf(at, end) >= _rules.reach.margin) continue;
      unawaited(_load(_here, end));
      final goesRound = _goesRound(_repeat) || _rules.wrapsWhenAsked;
      if (goesRound && _here.isAt(end) && _partAt(end.opposite) == null) {
        unawaited(_load(_startFrom(end.opposite), end));
      }
    }
  }

  /// How many items are left to play between [at] and [end] of the window.
  int _leftOf(int at, PlaybackEnd end) {
    final beyond = end == PlaybackEnd.newest
        ? _here.items.skip(at + 1)
        : _here.items.take(at);
    if (_listened == PlaybackListened.endsAt &&
        beyond.any((item) => !_plays(item))) {
      // Nothing past that one matters.
      return _rules.reach.margin;
    }
    return beyond.where(_plays).length;
  }

  Future<void> _load(_Stretch part, PlaybackEnd end) async {
    final edge = part.edges[end]!;
    if (edge.state != PlaybackSide.open) return;
    final reach = _rules.reach;
    final onlyAtHand = !edge.tookAtHand && reach.atHand > 0;
    if (!onlyAtHand && reach.page == 0) {
      edge.state = PlaybackSide.end;
      return;
    }
    edge
      ..state = PlaybackSide.loading
      ..tookAtHand = true;
    // A shuffled queue takes what it draws from at once, half on each side.
    final drawn = (_rules.shuffle.reach - part.items.length + 1) ~/ 2;
    final limit = switch (onlyAtHand) {
      true => reach.atHand,
      false when _order == PlaybackOrder.shuffled => max(reach.page, drawn),
      false => reach.page,
    };
    final changes = _changes;
    PlaybackPage? page;
    try {
      page = await _source.page(
        PlaybackPageRequest(
          from: part.items.isEmpty ? null : part.last(end).key,
          towards: end,
          limit: limit,
          onlyAtHand: onlyAtHand,
        ),
      );
    } on Object catch (error, stackTrace) {
      // Told by the state of the edge.
      MpxDiagnostics.current.emit(
        MpxEventLevel.warning,
        PlayerOp.pageNotRead,
        fields: () => {'towards': end.name},
        error: error,
        stackTrace: stackTrace,
      );
    }
    // Another part took its place meanwhile.
    if (!identical(part.edges[end], edge)) return;
    if (!identical(part, _here) && !identical(part, _there)) return;
    if (changes != _changes) {
      // The page may be of the list before the change.
      edge
        ..state = PlaybackSide.open
        ..tookAtHand = !onlyAtHand;
      return _load(part, end);
    }
    final leadsNowhere =
        page != null && page.items.isEmpty && !page.isEnd && !onlyAtHand;
    if (page == null || leadsNowhere) {
      edge.state = PlaybackSide.failed;
    } else {
      edge.state = page.isEnd || reach.page == 0
          ? PlaybackSide.end
          : PlaybackSide.open;
      edge.isListEnd = page.isEnd;
      part.join(page.items, end);
      _merge();
      _drawMore();
    }
    _fill();
    notifyListeners();
  }

  /// Makes one part of the two once they meet.
  void _merge() {
    final there = _there;
    if (there == null || !there.items.any(_here.items.contains)) return;
    _there = null;
    final all = {..._here.items, ...there.items}.toList()
      ..sort(_source.compare);
    for (final end in PlaybackEnd.values) {
      final last = end == PlaybackEnd.newest ? all.last : all.first;
      if (_here.last(end) == last) continue;
      final edge = _here.edges[end] = there.edges[end]!;
      // What was asked for the other part is not heard any more.
      if (edge.state == PlaybackSide.loading) edge.state = PlaybackSide.open;
    }
    _here.items
      ..clear()
      ..addAll(all);
  }
}

typedef _Found = ({
  PlaybackItem? item,
  ({_Stretch? part, PlaybackEnd end})? missing,
});

final class _Edge {
  PlaybackSide state = PlaybackSide.open;

  /// Whether the source was asked for what it has at hand.
  bool tookAtHand = false;

  /// Whether nothing lies beyond, not even something that is not to be had.
  bool isListEnd = false;
}

/// Items that stand next to each other in the source's list, oldest first.
final class _Stretch {
  _Stretch(this.items);

  final List<PlaybackItem> items;

  final Map<PlaybackEnd, _Edge> edges = {
    for (final end in PlaybackEnd.values) end: _Edge(),
  };

  /// Whether the list has nothing beyond [end] of these.
  bool isAt(PlaybackEnd end) => edges[end]!.state == PlaybackSide.end;

  int indexOf(PlaybackItemKey key) =>
      items.indexWhere((item) => item.key == key);

  /// The item nearest to [end].
  PlaybackItem last(PlaybackEnd end) =>
      end == PlaybackEnd.newest ? items.last : items.first;

  /// Takes [item] into its place, if that is here: between two of these, or at
  /// an end of the list.
  bool take(PlaybackItem item, Comparator<PlaybackItem> compare) {
    if (items.isEmpty) return false;
    final after = items.indexWhere((other) => compare(item, other) < 0);
    final end = switch (after) {
      0 => PlaybackEnd.oldest,
      -1 => PlaybackEnd.newest,
      _ => null,
    };
    if (end != null && !edges[end]!.isListEnd) return false;
    items.insert(after < 0 ? items.length : after, item);
    return true;
  }

  void join(List<PlaybackItem> more, PlaybackEnd end) =>
      items.insertAll(end == PlaybackEnd.newest ? items.length : 0, more);
}

/// The order a shuffled queue plays its items in. It is drawn once, from the
/// item it starts at, and only grows at its end.
final class _Draw {
  _Draw(this._random, this._rule);

  final Random _random;
  final PlaybackShuffle _rule;

  List<PlaybackItemKey> _keys = [];
  int _at = 0;

  /// The order of the round to come, once it was asked for.
  List<PlaybackItemKey>? _nextRound;

  /// The key beside [key], or null past an end that is not gone round.
  PlaybackItemKey? beside(
    PlaybackItemKey key, {
    required bool isBack,
    required bool wraps,
  }) {
    final at = _keys.indexOf(key);
    if (at < 0) return null;
    final to = isBack ? at - 1 : at + 1;
    if (to >= 0 && to < _keys.length) return _keys[to];
    if (!wraps) return null;
    if (isBack) return _keys.last;
    if (_rule.newRoundApart == null) return _keys.first;
    return (_nextRound ??= _drawRound()).first;
  }

  List<PlaybackItemKey> _drawRound() {
    final apart = min(_rule.newRoundApart ?? 0, _keys.length - 1);
    final split = _keys.length - apart;
    return [
      ..._keys.take(split).toList()..shuffle(_random),
      ..._keys.skip(split),
    ];
  }

  /// The queue has the item named [key] now.
  void follow(PlaybackItemKey key) {
    final isLast = _at == _keys.length - 1;
    if (_nextRound case [final first, ...] when isLast && first == key) {
      _keys = _nextRound!;
      _nextRound = null;
      _at = 0;
      return;
    }
    final to = _keys.indexOf(key);
    final isBeside =
        (to - _at).abs() <= 1 ||
        (isLast && to == 0) ||
        (_at == 0 && to == _keys.length - 1);
    if (to >= 0 && isBeside) {
      _at = to;
      return;
    }
    // A picked one comes after the one left.
    if (to >= 0) _keys.removeAt(to);
    if (to >= 0 && to < _at) _at--;
    _at = _keys.isEmpty ? 0 : _at + 1;
    _keys.insert(_at, key);
    _nextRound = null;
  }

  /// Draws those of [keys] that are new.
  void take(Iterable<PlaybackItemKey> keys) {
    final known = _keys.toSet();
    final fresh = [...keys.where((key) => !known.contains(key))];
    if (fresh.isEmpty) return;
    _keys.addAll(fresh..shuffle(_random));
    _nextRound = null;
  }

  void remove(PlaybackItemKey key) {
    final at = _keys.indexOf(key);
    if (at < 0) return;
    _keys.removeAt(at);
    if (at < _at) _at--;
    _nextRound = null;
  }
}

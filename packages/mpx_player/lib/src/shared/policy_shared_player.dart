import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/backend/player_backend.dart';
import 'package:mpx_player/src/backend/player_engine_table.dart';
import 'package:mpx_player/src/player/player_op.dart';
import 'package:mpx_player/src/player/player_state.dart';
import 'package:mpx_player/src/shared/level_pace.dart';
import 'package:mpx_player/src/shared/playback_heard.dart';
import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/playback_level.dart';
import 'package:mpx_player/src/shared/playback_listened_sink.dart';
import 'package:mpx_player/src/shared/playback_memory_policy.dart';
import 'package:mpx_player/src/shared/playback_queue.dart';
import 'package:mpx_player/src/shared/playback_slot_state.dart';
import 'package:mpx_player/src/shared/playback_store.dart';
import 'package:mpx_player/src/shared/playback_volume.dart';
import 'package:mpx_player/src/shared/shared_player.dart';
import 'package:mpx_player/src/shared/shared_player_policy.dart';

part 'slot.dart';

/// The [SharedPlayer] that follows a [SharedPlayerPolicy], over the engines of
/// [PlayerBackends] and under a [SoundArbiter].
///
/// One state machine for every platform. Each slot files the claim of its
/// item's kind and does what the verdicts say, so the one sound at a time of a
/// platform is the other slot paused or emptied by a verdict, never a rule in
/// here.
final class PolicySharedPlayer implements SharedPlayer {
  /// Creates the app's player.
  ///
  /// [arbiter] is the app's one arbiter and [routes] the route policy it was
  /// made with. [transfers] fetch the items that must be whole; without them
  /// everything is played as it comes. [listened] hears how far each item got.
  /// [heard] gets what was heard of each play. [store] remembers speeds and places over a restart; without it they last
  /// as long as the player.
  /// [mayFetchAhead] is asked before an item is fetched ahead of its turn
  /// ([SharedPlayerPolicy.fetchesNext]). [isInForeground] is asked before a
  /// pause fades.
  PolicySharedPlayer({
    required PlayerBackends backends,
    required SoundArbiter arbiter,
    this.policy = const SharedPlayerPolicy(),
    SoundRoutePolicy routes = const SoundRoutePolicy(),
    TrackedTransfers? transfers,
    PlaybackListenedSink? listened,
    PlaybackHeardSink? heard,
    PlaybackStore? store,
    bool Function(PlaybackItem next) mayFetchAhead = _always,
    bool Function() isInForeground = _isResumed,
  }) : _backends = backends,
       _arbiter = arbiter,
       _routes = routes,
       _transfers = transfers,
       _listened = listened,
       _heard = heard,
       _store = store,
       _mayFetchAhead = mayFetchAhead,
       _isInForeground = isInForeground;

  static bool _always(PlaybackItem _) => true;

  static bool _isResumed() =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  @override
  final SharedPlayerPolicy policy;

  final PlayerBackends _backends;
  final SoundArbiter _arbiter;
  final SoundRoutePolicy _routes;
  final TrackedTransfers? _transfers;
  final PlaybackListenedSink? _listened;
  final PlaybackHeardSink? _heard;
  final PlaybackStore? _store;
  final bool Function(PlaybackItem next) _mayFetchAhead;
  final bool Function() _isInForeground;

  late final _Slot _voice = _Slot(this, PlaybackSlotKind.voice);
  late final _Slot _music = _Slot(this, PlaybackSlotKind.music);
  late final List<_Slot> _slots = [_voice, _music];

  final ValueNotifier<PlaybackSlot?> _foremost = ValueNotifier(null);
  final ValueNotifier<PlaybackRefusal?> _refusal = ValueNotifier(null);
  late final ValueNotifier<PlaybackVolume> _volume = ValueNotifier(
    PlaybackVolume(policy.volume.initial),
  );
  final Map<PlaybackItemKey, _ItemState> _watched = {};

  /// The engines that fade out behind their items.
  final Set<_Tail> _tails = {};
  bool _isDisposed = false;

  @override
  PlaybackSlot get voice => _voice;

  @override
  PlaybackSlot get music => _music;

  @override
  ValueListenable<PlaybackSlot?> get foremost => _foremost;

  @override
  ValueListenable<PlaybackRefusal?> get refusal => _refusal;

  @override
  ValueListenable<PlaybackVolume> get volume => _volume;

  @override
  void setVolume(double level) {
    final loudest = SoundKind.holding
        .map(policy.volume.loudestOf)
        .reduce((a, b) => a > b ? a : b);
    _setVolume(PlaybackVolume(level.clamp(0, loudest).toDouble()));
  }

  @override
  void setMuted({required bool muted}) =>
      _setVolume(PlaybackVolume(_volume.value.level, isMuted: muted));

  void _setVolume(PlaybackVolume volume) {
    if (_isDisposed) return;
    _volume.value = volume;
    for (final slot in _slots) {
      slot._now?.setVolume();
    }
  }

  @override
  ValueListenable<PlaybackSlotState> watch(PlaybackItemKey key) =>
      _watched[key] ?? _ItemState(this, key);

  @override
  bool canPlay(PlaybackItem item) => _backendOf(item) != null;

  PlayerBackend? _backendOf(PlaybackItem item) =>
      _backends.backendFor(item.kind, item.mimeType);

  _Slot _slotOf(SoundKind kind) => _slots[PlaybackSlotKind.of(kind).index];

  @override
  void play(PlaybackItem item, {PlaybackQueue? queue, Duration? startAt}) {
    if (_isDisposed) return;
    _slotOf(item.kind)._play(item, queue: queue, startAt: startAt);
  }

  @override
  T? volumeKeyPressed<T extends Object>(Iterable<PlaybackSighting<T>> visible) {
    final rule = policy.volumeKey;
    final holders = _arbiter.holders;
    if (_isDisposed || rule == null) return null;
    if (holders.any((claim) => claim.kind == SoundKind.call)) return null;
    return rule.pick(
      visible,
      isAtRest: holders.isEmpty && !_arbiter.otherAppPlays,
      slotsAreEmpty: _foremost.value == null,
    );
  }

  @override
  void leaveOwner(String owner) {
    for (final slot in _slots) {
      final item = slot._now?.item;
      if (item == null || item.key.owner != owner) continue;
      switch (policy.whenOwnerLeavesOf(item.kind)) {
        case PlaybackLeaving.goesOn:
          break;
        case PlaybackLeaving.pauses:
          slot.pause();
        case PlaybackLeaving.stops:
          slot.close();
      }
    }
  }

  @override
  void lock() {
    for (final slot in _slots) {
      final kind = slot._now?.item.kind;
      if (policy.stopsWhenLocked.contains(kind)) slot.close();
    }
  }

  void _refuse(PlaybackItem item, PlaybackProblem problem) =>
      _refusal.value = PlaybackRefusal(item, problem);

  static void _fileNotAsked(
    Object error,
    StackTrace stackTrace, {
    required bool isAhead,
  }) => MpxDiagnostics.current.emit(
    isAhead ? MpxEventLevel.warning : MpxEventLevel.error,
    PlayerOp.fileNotAsked,
    fields: () => {'ahead': isAhead},
    error: error,
    stackTrace: stackTrace,
  );

  void _slotChanged(PlaybackItemKey? before, PlaybackItemKey? now) {
    _foremost.value = _slots
        .where((slot) => slot._state.value is PlaybackSlotState$Holding)
        .firstOrNull;
    for (final key in {before, now}) {
      _watched[key]?.changed();
    }
  }

  @override
  void dispose() {
    if (_isDisposed) return;
    for (final slot in _slots) {
      slot._leave(fade: Duration.zero);
    }
    _isDisposed = true;
    for (final tail in [..._tails]) {
      tail.end();
    }
    for (final slot in _slots) {
      slot._dispose();
    }
    _foremost.dispose();
    _refusal.dispose();
    _volume.dispose();
  }
}

/// What the slot of one item does while the item is its own. It is known to
/// the player only while someone listens.
final class _ItemState extends ChangeNotifier
    implements ValueListenable<PlaybackSlotState> {
  _ItemState(this._player, this._key);

  final PolicySharedPlayer _player;
  final PlaybackItemKey _key;

  @override
  PlaybackSlotState get value {
    for (final slot in _player._slots) {
      if (slot._state.value.item?.key == _key) return slot._state.value;
    }
    return const PlaybackSlotState$Empty();
  }

  // Another one for the same key may be the one that is known.
  _ItemState get _known => _player._watched[_key] ?? this;

  @override
  void addListener(VoidCallback listener) {
    if (!identical(_known, this)) return _known.addListener(listener);
    super.addListener(listener);
    _player._watched[_key] = this;
  }

  @override
  void removeListener(VoidCallback listener) {
    if (!identical(_known, this)) return _known.removeListener(listener);
    super.removeListener(listener);
    if (!hasListeners) _player._watched.remove(_key);
  }

  void changed() => notifyListeners();
}

/// An engine whose item left while it sounded: it fades, then goes.
final class _Tail {
  _Tail(this._player, this._engine, this._lease, Duration fade) {
    _player._tails.add(this);
    _engine.setVolume(0, over: fade);
    _timer = Timer(fade, end);
  }

  final PolicySharedPlayer _player;
  final PlayerEngine _engine;
  final ContentFileLease? _lease;
  late final Timer _timer;

  void end() {
    if (!_player._tails.remove(this)) return;
    _timer.cancel();
    _engine.dispose();
    unawaited(_lease?.release());
  }
}

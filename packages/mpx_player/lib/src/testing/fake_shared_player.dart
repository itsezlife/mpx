import 'package:flutter/foundation.dart';
import 'package:mpx_player/src/player/player_state.dart';
import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/playback_level.dart';
import 'package:mpx_player/src/shared/playback_queue.dart';
import 'package:mpx_player/src/shared/playback_slot_state.dart';
import 'package:mpx_player/src/shared/playback_volume.dart';
import 'package:mpx_player/src/shared/shared_player.dart';
import 'package:mpx_player/src/shared/shared_player_policy.dart';

/// A [SharedPlayer] without engines and without an arbiter, for tests of what
/// shows one: an item plays as soon as it is asked to and stands at one place
/// until the test moves it. The slots do not mind each other.
///
/// [FakePlaybackSlot.show] puts a slot into any state.
final class FakeSharedPlayer implements SharedPlayer {
  /// Creates a player that refuses the items named in [unplayable].
  FakeSharedPlayer({
    this.policy = const SharedPlayerPolicy(),
    this.unplayable = const {},
  });

  @override
  final SharedPlayerPolicy policy;

  /// The items nothing plays.
  final Set<PlaybackItemKey> unplayable;

  /// Why the next start is refused; used up by it.
  PlaybackProblem? refuseNext;

  /// Every item asked for, oldest first.
  final List<PlaybackItem> played = [];

  @override
  late final FakePlaybackSlot voice = FakePlaybackSlot._(
    this,
    PlaybackSlotKind.voice,
  );

  @override
  late final FakePlaybackSlot music = FakePlaybackSlot._(
    this,
    PlaybackSlotKind.music,
  );

  final ValueNotifier<PlaybackSlot?> _foremost = ValueNotifier(null);
  final ValueNotifier<PlaybackRefusal?> _refusal = ValueNotifier(null);
  late final ValueNotifier<PlaybackVolume> _volume = ValueNotifier(
    PlaybackVolume(policy.volume.initial),
  );
  final Map<PlaybackItemKey, ValueNotifier<PlaybackSlotState>> _watched = {};
  bool _isDisposed = false;

  /// Whether [dispose] ran.
  bool get isDisposed => _isDisposed;

  @override
  ValueListenable<PlaybackSlot?> get foremost => _foremost;

  @override
  ValueListenable<PlaybackRefusal?> get refusal => _refusal;

  @override
  ValueListenable<PlaybackVolume> get volume => _volume;

  @override
  void setVolume(double level) =>
      _volume.value = PlaybackVolume(level.clamp(0, 1).toDouble());

  @override
  void setMuted({required bool muted}) =>
      _volume.value = PlaybackVolume(_volume.value.level, isMuted: muted);

  FakePlaybackSlot _slotOf(PlaybackItem item) =>
      PlaybackSlotKind.of(item.kind) == PlaybackSlotKind.voice ? voice : music;

  PlaybackSlotState _of(PlaybackItemKey key) => [voice, music]
      .map((slot) => slot.state.value)
      .firstWhere(
        (state) => state.item?.key == key,
        orElse: () => const PlaybackSlotState$Empty(),
      );

  @override
  ValueListenable<PlaybackSlotState> watch(PlaybackItemKey key) =>
      _watched.putIfAbsent(key, () => ValueNotifier(_of(key)));

  @override
  bool canPlay(PlaybackItem item) => !unplayable.contains(item.key);

  @override
  void play(PlaybackItem item, {PlaybackQueue? queue, Duration? startAt}) {
    if (_isDisposed) return;
    played.add(item);
    final problem =
        refuseNext ?? (canPlay(item) ? null : PlaybackProblem.unplayable);
    refuseNext = null;
    if (problem != null) {
      _refusal.value = PlaybackRefusal(item, problem);
      return;
    }
    _refusal.value = null;
    _slotOf(item)._play(item, queue, startAt);
  }

  @override
  T? volumeKeyPressed<T extends Object>(
    Iterable<PlaybackSighting<T>> visible,
  ) => policy.volumeKey?.pick(
    visible,
    isAtRest: _foremost.value == null,
    slotsAreEmpty: _foremost.value == null,
  );

  @override
  void leaveOwner(String owner) {
    for (final slot in [voice, music]) {
      final item = slot.state.value.item;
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
    for (final slot in [voice, music]) {
      final kind = slot.state.value.item?.kind;
      if (policy.stopsWhenLocked.contains(kind)) slot.close();
    }
  }

  @override
  void dispose() {
    voice.close();
    music.close();
    _isDisposed = true;
  }

  void _changed() {
    _foremost.value = voice.state.value.item != null
        ? voice
        : music.state.value.item != null
        ? music
        : null;
    _watched.forEach((key, watched) => watched.value = _of(key));
  }
}

/// A slot of a [FakeSharedPlayer].
final class FakePlaybackSlot implements PlaybackSlot {
  FakePlaybackSlot._(this._player, this.kind);

  final FakeSharedPlayer _player;

  @override
  final PlaybackSlotKind kind;

  final ValueNotifier<PlaybackSlotState> _state = ValueNotifier(
    const PlaybackSlotState$Empty(),
  );

  /// The picture shown; a test sets it.
  @override
  final ValueNotifier<PlayerState?> picture = ValueNotifier(null);

  /// The level shown; a test sets it.
  @override
  final ValueNotifier<PlaybackLevel?> level = ValueNotifier(null);

  /// The queue shown; a test may set it.
  @override
  final ValueNotifier<PlaybackQueue?> queue = ValueNotifier(null);

  PlaybackQueue? get _queue => queue.value;
  Duration _position = Duration.zero;
  double? _rate;
  double _speed = 1;
  double? _other;
  PlaybackRepeat _repeat = PlaybackRepeat.off;
  PlaybackOrder _order = PlaybackOrder.normal;
  PlaybackStep? _awaited;

  @override
  ValueListenable<PlaybackSlotState> get state => _state;

  @override
  Duration get position => _position;

  /// Moves the playhead as time does, which tells nobody.
  set position(Duration value) => _position = value;

  /// The rate of the scan under way, or null.
  double? get scanRate => _rate;

  /// Puts the slot into [state], whatever it was.
  void show(PlaybackSlotState state) {
    if (state is PlaybackSlotState$Holding) _position = state.position;
    _speed = state.speed;
    _repeat = state.repeat;
    _order = state.order;
    _state.value = state;
    _player._changed();
  }

  /// Ends the item as its last sample does.
  void end() => _step(PlaybackStep.ended);

  void _play(PlaybackItem item, PlaybackQueue? queue, Duration? startAt) {
    final isSame = _state.value.item == item;
    if (queue != null || !isSame) _setQueue(queue ?? PlaybackList([item]));
    if (startAt != null || !isSame) _position = startAt ?? Duration.zero;
    _awaited = null;
    _hold(item, isOn: true);
    if (queue != null || !isSame) _tellQueue();
  }

  PlaybackMove _move(PlaybackStep step) =>
      PlaybackMove(step, order: _order, repeat: _repeat, position: _position);

  void _tellQueue() {
    if (_state.value.item case final item?) {
      _queue?.follow(item, order: _order, repeat: _repeat);
    }
  }

  void _hold(PlaybackItem item, {required bool isOn}) {
    bool leads(PlaybackStep step) {
      final queue = _queue;
      if (queue == null) return false;
      final move = _move(step);
      return queue.neighbour(item.key, move) != null ||
          queue.awaits(item.key, move);
    }

    final create = switch (isOn) {
      true when _awaited == PlaybackStep.ended => PlaybackSlotState$Loading.new,
      true => PlaybackSlotState$Playing.new,
      false => PlaybackSlotState$Paused.new,
    };
    show(
      create(
        item,
        speed: _speed,
        repeat: _repeat,
        order: _order,
        position: _position,
        duration: item.duration,
        hasNext: leads(PlaybackStep.next),
        hasPrevious: leads(PlaybackStep.previous),
      ),
    );
  }

  void _again({bool? isOn}) {
    final state = _state.value;
    if (state.item case final item?) _hold(item, isOn: isOn ?? state.isOn);
  }

  void _setQueue(PlaybackQueue? queue) {
    _queue?.removeListener(_queueChanged);
    this.queue.value = queue?..addListener(_queueChanged);
  }

  void _queueChanged() {
    final item = _state.value.item;
    if (item == null) return;
    if (!_queue!.contains(item.key)) return close();
    _awaited == null ? _again() : _step(_awaited!);
  }

  void _step(PlaybackStep step) {
    final item = _state.value.item;
    if (item == null) return;
    final next = _queue?.neighbour(item.key, _move(step));
    _awaited = null;
    if (next != null) {
      _position = Duration.zero;
      _hold(next, isOn: true);
      _tellQueue();
    } else if (_queue?.awaits(item.key, _move(step)) ?? false) {
      _awaited = step;
      _again();
    } else if (step == PlaybackStep.ended) {
      switch (_player.policy.atQueueEndOf(kind)) {
        case PlaybackQueueEnd.leaves:
          close();
        case PlaybackQueueEnd.staysAtStart:
          _position = Duration.zero;
          _hold(item, isOn: false);
      }
    }
  }

  @override
  void play() => _again(isOn: true);

  @override
  void pause() {
    _awaited = null;
    _again(isOn: false);
  }

  @override
  void seekTo(Duration position) {
    if (_state.value.item == null) return;
    _position = position.isNegative ? Duration.zero : position;
    _awaited = null;
    _again();
  }

  @override
  void holdPosition({bool pauses = false}) {}

  @override
  void releasePosition({bool plays = false}) {
    if (plays) play();
  }

  @override
  void setSpeed(double speed) {
    _speed = _player.policy.speeds.round(speed);
    if (_speed != 1) _other = _speed;
    _settingChanged();
  }

  @override
  double get otherSpeed => _other ?? _player.policy.speeds.other;

  @override
  void scan(double? rate) => _rate = _state.value.isOn ? rate : null;

  @override
  void setRepeat(PlaybackRepeat repeat) {
    _repeat = repeat;
    _tellQueue();
    _settingChanged();
  }

  void _settingChanged() => _state.value.item == null
      ? show(
          PlaybackSlotState$Empty(
            speed: _speed,
            repeat: _repeat,
            order: _order,
          ),
        )
      : _again();

  @override
  void setOrder(PlaybackOrder order) {
    _order = order;
    _tellQueue();
    _settingChanged();
  }

  @override
  void next() => _step(PlaybackStep.next);

  @override
  void previous() => _step(PlaybackStep.previous);

  @override
  void close() {
    _awaited = null;
    _setQueue(null);
    _position = Duration.zero;
    _rate = null;
    show(
      PlaybackSlotState$Empty(speed: _speed, repeat: _repeat, order: _order),
    );
  }
}

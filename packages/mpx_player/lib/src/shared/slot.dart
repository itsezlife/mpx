part of 'policy_shared_player.dart';

final class _Slot implements PlaybackSlot {
  _Slot(this._player, this.kind);

  final PolicySharedPlayer _player;

  @override
  final PlaybackSlotKind kind;

  late final ValueNotifier<PlaybackSlotState> _state = ValueNotifier(
    PlaybackSlotState$Empty(speed: _speeds.speed),
  );
  final ValueNotifier<PlayerState?> _picture = ValueNotifier(null);
  _Playback? _now;
  final ValueNotifier<PlaybackQueue?> _shownQueue = ValueNotifier(null);

  /// Why the queue was asked for an item it is still fetching; null while
  /// nothing is waited for.
  PlaybackStep? _awaited;

  /// The item last fetched ahead.
  PlaybackItemKey? _fetched;
  bool _isFetching = false;

  /// The speeds chosen; an item may be too short for them.
  late PlaybackKeptSpeed _speeds =
      _player._store?.speedOf(kind) ?? const PlaybackKeptSpeed(1);
  double? _scan;
  PlaybackRepeat _repeat = PlaybackRepeat.off;
  PlaybackOrder _order = PlaybackOrder.normal;

  @override
  ValueListenable<PlaybackSlotState> get state => _state;

  @override
  ValueListenable<PlayerState?> get picture => _picture;

  @override
  ValueListenable<PlaybackLevel?> get level => _level;
  late final _SlotLevel _level = _SlotLevel(this);

  @override
  Duration get position => _now?.position ?? Duration.zero;

  SharedPlayerPolicy get _policy => _player.policy;

  // --- Commands ---

  void _play(PlaybackItem item, {PlaybackQueue? queue, Duration? startAt}) {
    final now = _now;
    if (now != null && now.item.key == item.key) {
      if (queue != null) {
        _setQueue(queue);
        _tellQueue();
      }
      if (startAt != null) seekTo(startAt);
      return play();
    }
    _start(item, startAt: startAt, queue: queue ?? PlaybackList([item]));
    _show();
  }

  @override
  void play() {
    final now = _now;
    if (now == null) return;
    if (now.failure != null) {
      _start(now.item, startAt: now.position);
    } else {
      now.play();
    }
    _show();
  }

  @override
  void pause() {
    _awaited = null;
    _now?.pause();
    _show();
  }

  @override
  void seekTo(Duration position) {
    final now = _now;
    now?.seekTo(position.isNegative ? Duration.zero : position);
    final wasEnded = _awaited == PlaybackStep.ended;
    _awaited = null;
    if (wasEnded) {
      now?.claim?.sound();
      now?._sound();
    }
    _show();
  }

  @override
  void holdPosition({bool pauses = false}) => _now?.hold(pauses: pauses);

  @override
  void releasePosition({bool plays = false}) {
    _now?.release();
    if (plays) play();
  }

  @override
  void setSpeed(double speed) {
    final chosen = _policy.speeds.round(speed);
    _speeds = PlaybackKeptSpeed(
      chosen,
      other: chosen == 1 ? _speeds.other : chosen,
    );
    _player._store?.keepSpeed(kind, _speeds);
    _now?.setSpeed();
    _show();
  }

  @override
  double get otherSpeed => _speeds.other ?? _policy.speeds.other;

  @override
  void scan(double? rate) {
    if (rate != null && _state.value is! PlaybackSlotState$Playing) return;
    _scan = rate;
    _now
      ?..setSpeed()
      ..listen();
  }

  @override
  ValueListenable<PlaybackQueue?> get queue => _shownQueue;

  PlaybackQueue? get _queue => _shownQueue.value;

  @override
  void setRepeat(PlaybackRepeat repeat) {
    _repeat = repeat;
    _tellQueue();
    _show();
  }

  @override
  void setOrder(PlaybackOrder order) {
    _order = order;
    _tellQueue();
    _show();
  }

  @override
  void next() => _step(PlaybackStep.next);

  @override
  void previous() => _step(PlaybackStep.previous);

  @override
  void close() => _leave();

  // --- Items ---

  /// Makes [item] the slot's and plays it, from [queue] when one is given.
  /// Without [startAt] it goes on from where it was left. False when it was
  /// refused at once: the slot is as it was then.
  bool _start(PlaybackItem item, {Duration? startAt, PlaybackQueue? queue}) {
    if (_player._isDisposed) return false;
    final backend = _player._backendOf(item);
    if (backend == null) {
      _player._refuse(item, PlaybackProblem.unplayable);
      return false;
    }
    final before = _now;
    final next = _Playback(this, item, backend, startAt ?? _placeOf(item));
    // On the claim of the one before: nothing else is to sound between them.
    next.claim = before?.claim;
    before?.claim = null;
    if (next.needsWhole) {
      next.claim?.fallSilent();
    } else if (!next.claimSound()) {
      before?.claim = next.claim;
      next.claim = null;
      return false;
    }
    next.claim?.owner = next;
    _scan = null;
    _awaited = null;
    _now = next;
    if (queue != null) _setQueue(queue);
    _tellQueue();
    // Only a new try is of the item before.
    if (before?.item.key == item.key) next._told.addAll(before!._told);
    before?.end(_policy.fades.of(before.item.kind).stop, isReplaced: true);
    if (_policy.positions[item.kind]?.keeping == PlaybackKeeping.whenReplaced) {
      _player._store?.forgetPosition(item.key);
    }
    next.reach(PlaybackMoment.asked);
    next.open();
    return true;
  }

  /// Where [item] was left, if it is to go on from there.
  Duration _placeOf(PlaybackItem item) {
    final rule = _policy.positions[item.kind];
    final place = _player._store?.positionOf(item.key);
    if (rule == null || place == null) return Duration.zero;
    final length = item.duration;
    return length == null || rule.keeps(place, length) ? place : Duration.zero;
  }

  void _step(PlaybackStep step) {
    final now = _now;
    if (now == null) return;
    final (next, isAwaited) = _lookFor(step);
    _awaited = isAwaited ? step : null;
    if (next == null) return;
    if (next.key != now.item.key) {
      _start(next);
    } else {
      now
        ..seekTo(Duration.zero)
        ..play();
    }
    _show();
  }

  /// The item of [now] reached its end.
  void _ended(_Playback now) {
    _player._store?.forgetPosition(now.item.key);
    now.reportHeard();
    final (next, isAwaited) = _lookFor(PlaybackStep.ended);
    if (isAwaited) {
      _awaited = PlaybackStep.ended;
      now.claim?.fallSilent();
    } else if (next == null) {
      switch (_policy.atQueueEndOf(kind)) {
        case PlaybackQueueEnd.leaves:
          return _leave();
        case PlaybackQueueEnd.staysAtStart:
          now.rest();
      }
    } else if (next.key == now.item.key) {
      now.startOver();
    } else if (!_start(next)) {
      return _leave();
    }
    _show();
  }

  /// The nearest item in the direction of [step] that something here plays,
  /// and whether the queue is still fetching what may be one.
  (PlaybackItem?, bool isAwaited) _lookFor(PlaybackStep step) {
    final now = _now;
    final queue = _queue;
    if (now == null || queue == null) return (null, false);
    final move = PlaybackMove(
      step,
      order: _order,
      repeat: _repeat,
      position: now.position,
    );
    final passed = <PlaybackItemKey>{};
    var from = now.item.key;
    while (true) {
      final item = queue.neighbour(from, move);
      if (item == null) return (null, queue.awaits(from, move));
      if (_player.canPlay(item)) return (item, false);
      if (!passed.add(item.key)) return (null, false);
      from = item.key;
    }
  }

  bool _leads(PlaybackStep step) {
    final (item, isAwaited) = _lookFor(step);
    return item != null || isAwaited;
  }

  /// Has the item after that of [now] fetched, when the policy wants it now.
  Future<void> _fetchNext(_Playback now) async {
    final transfers = _player._transfers;
    final when = _policy.fetchesNextOf(now.item.kind);
    if (transfers == null || when == PlaybackFetchAhead.never) return;
    final (next, _) = _lookFor(PlaybackStep.ended);
    if (_isFetching || next == null) return;
    if (next.key == now.item.key || next.key == _fetched) return;
    if (!_player._mayFetchAhead(next)) return;
    // The slot and its queue may go on while the files are asked for.
    bool isStillNext() =>
        identical(_now, now) &&
        _lookFor(PlaybackStep.ended).$1?.key == next.key;
    _isFetching = true;
    try {
      if (when == PlaybackFetchAhead.onceWhole &&
          !await _isHere(transfers, now.item)) {
        return;
      }
      final isHere = await _isHere(transfers, next);
      if (!isStillNext()) return;
      _fetched = next.key;
      // One its user cancelled is not started again behind their back.
      final isCancelled =
          transfers.watch(next.media).value is AssetTransfer$AwaitingUser;
      if (isHere || isCancelled || _player._isDisposed) return;
      transfers.download(next.media, origin: TransferOrigin.auto);
    } on Object catch (error, stackTrace) {
      _fetched = next.key;
      PolicySharedPlayer._fileNotAsked(error, stackTrace, isAhead: true);
    } finally {
      _isFetching = false;
      // What came meanwhile was turned away by this one.
      if (_now case final later?
          when _state.value is PlaybackSlotState$Playing && !isStillNext()) {
        unawaited(_fetchNext(later));
      }
    }
  }

  static Future<bool> _isHere(
    TrackedTransfers transfers,
    PlaybackItem item,
  ) async {
    final lease = await transfers.leaseFile(item.media);
    unawaited(lease?.release());
    return lease != null;
  }

  void _setQueue(PlaybackQueue? queue) {
    if (identical(queue, _queue)) return;
    _queue?.removeListener(_queueChanged);
    _shownQueue.value = queue?..addListener(_queueChanged);
  }

  void _tellQueue() {
    final now = _now;
    if (now != null) _queue?.follow(now.item, order: _order, repeat: _repeat);
  }

  void _queueChanged() {
    final now = _now;
    if (now == null) return;
    if (!_queue!.contains(now.item.key)) {
      _leave();
      _player._store?.forgetPosition(now.item.key);
      return;
    }
    switch (_awaited) {
      case null:
        _show();
      case PlaybackStep.ended:
        _ended(now);
      case final step:
        _step(step);
    }
  }

  /// Empties the slot. What sounds fades over [fade], the policy's when null.
  void _leave({Duration? fade}) {
    final now = _now;
    if (now == null) return;
    _now = null;
    _scan = null;
    _awaited = null;
    _setQueue(null);
    now.end(fade ?? _policy.fades.of(now.item.kind).stop);
    _show();
  }

  /// Frees what it tells with, once the player is disposed.
  void _dispose() {
    _state.dispose();
    _picture.dispose();
    _level.dispose();
    _shownQueue.dispose();
  }

  // --- Telling ---

  void _show() {
    if (_player._isDisposed) return;
    final before = _state.value;
    final now = _now?..listen();
    final next =
        now?.state ??
        PlaybackSlotState$Empty(
          speed: _speeds.speed,
          repeat: _repeat,
          order: _order,
        );
    _picture.value = now?.picture;
    if (next is! PlaybackSlotState$Playing ||
        next.item.key != before.item?.key) {
      _level.value = null;
    }
    if (next == before) return;
    if (next is PlaybackSlotState$Playing) _player._refusal.value = null;
    _state.value = next;
    // A listener may have moved the slot on, which was told by then.
    if (identical(_state.value, next)) {
      _player._slotChanged(before.item?.key, next.item?.key);
    } else {
      _player._slotChanged(before.item?.key, null);
    }
    if (now == null) return;
    if (next is! PlaybackSlotState$Playing) {
      now.stopWatching();
      if (next is! PlaybackSlotState$Loading) now.keepPlace();
      return;
    }
    now.reach(PlaybackMoment.playing);
    if (!identical(now, _now)) return;
    now.watch();
    unawaited(_fetchNext(now));
  }
}

/// The level of a slot, read while somebody listens.
final class _SlotLevel extends ValueNotifier<PlaybackLevel?> {
  _SlotLevel(this._slot) : super(null);

  final _Slot _slot;
  final LevelPace pace = LevelPace();
  bool _isRead = false;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _follow();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    _follow();
  }

  void _follow() {
    if (hasListeners == _isRead) return;
    _isRead = hasListeners;
    if (!_isRead) value = null;
    _slot._now?.tapSound();
  }
}

/// A claim of a slot, handed from an item to the next of its kind.
final class _Claim {
  _Claim(this.kind, this.owner);

  final SoundKind kind;

  /// Whose verdicts these are; null for nobody's any more.
  _Playback? owner;
  late final SoundHandle handle;
  bool _isSilent = false;

  /// Whether the verdict lets it sound.
  bool get maySound => switch (handle.verdict) {
    SoundVerdict$GoOn() || SoundVerdict$GoOnAtLevel() => !handle.isOver,
    _ => false,
  };

  /// Whether [kind] can go on with this claim.
  bool servesFor(SoundKind kind) =>
      this.kind == kind &&
      !handle.isOver &&
      (maySound || handle.verdict is SoundVerdict$Wait);

  double get level => switch (handle.verdict) {
    SoundVerdict$GoOnAtLevel(:final level) => level,
    _ => 1,
  };

  void fallSilent() {
    if (_isSilent) return;
    _isSilent = true;
    handle.answer(SoundAnswer.silent);
  }

  void sound() {
    if (!_isSilent) return;
    _isSilent = false;
    handle.answer(SoundAnswer.done);
  }

  void obeyed({required bool wasHeard}) {
    _isSilent = !wasHeard;
    handle.answer(wasHeard ? SoundAnswer.done : SoundAnswer.silent);
  }

  void giveUp() {
    owner = null;
    handle.dispose();
  }
}

/// One item in its slot, from its start until another takes its place.
final class _Playback {
  _Playback(this.slot, this.item, this.backend, this._startAt);

  final _Slot slot;
  final PlaybackItem item;
  final PlayerBackend backend;
  _Claim? claim;

  PlayerEngine? _engine;
  ContentFileLease? _lease;
  // Where the engine starts, while there is none.
  Duration _startAt;
  Timer? _pausing;
  // The way in that is still to be made.
  Duration _fadeIn = Duration.zero;

  // What the engine said of its length, and the speed it was given.
  Duration? _length;
  double? _speedSet;

  bool _wantsPlay = true;
  bool _comesBack = false;
  bool _isHeld = false;
  bool _isHere = false;
  bool _isAsking = false;
  bool _waitsForDownload = false;
  bool _watchesDownload = false;
  bool _wasHeard = false;
  bool _wasRefused = false;
  bool _wasOn = false;
  bool _isOver = false;

  /// The moments the listened sink was told of.
  final Set<PlaybackMoment> _told = {};
  Timer? _progress;
  Timer? _keeping;

  /// The stretches heard and not reported, and where the one of now began.
  final List<PlayerTimeRange> _heard = [];
  Duration? _heardFrom;
  Timer? _silence;

  // Where it sounds from, until it moved on.
  Duration _soundsFrom = Duration.zero;

  /// Why it cannot play.
  (PlaybackProblem, Object?)? failure;

  PolicySharedPlayer get _player => slot._player;
  PlaybackFade get _fades => _player.policy.fades.of(item.kind);

  bool get needsWhole =>
      _player._transfers != null &&
      (item.needsWhole || _player.policy.needsWhole.contains(item.kind));

  // Whether anything of it was heard: before it was moved, or since.
  bool get _hasSounded => _wasHeard || position > _startAt;

  Duration get position => _engine?.position ?? _startAt;

  PlayerState? get _engineState => _engine?.state.value;

  bool get _isMoving =>
      (_engineState?.playing ?? false) &&
      _engineState?.phase == PlayerPhase.ready;

  PlayerState? get picture =>
      item.kind == SoundKind.roundMessage ? _engineState : null;

  PlaybackSlotState get state {
    final speed = this.speed;
    final repeat = slot._repeat;
    final order = slot._order;
    final position = this.position;
    final duration = this.duration;
    final buffered = _engineState?.buffered ?? const <PlayerTimeRange>[];
    final hasNext = slot._leads(PlaybackStep.next);
    final hasPrevious = slot._leads(PlaybackStep.previous);
    if (failure case (final problem, final error)) {
      return PlaybackSlotState$Failed(
        item,
        problem,
        error: error,
        speed: speed,
        repeat: repeat,
        order: order,
        position: position,
        duration: duration,
        hasNext: hasNext,
        hasPrevious: hasPrevious,
      );
    }
    if (!_wantsPlay) {
      return PlaybackSlotState$Paused(
        item,
        comesBack: _comesBack,
        speed: speed,
        repeat: repeat,
        order: order,
        position: position,
        duration: duration,
        buffered: buffered,
        hasNext: hasNext,
        hasPrevious: hasPrevious,
      );
    }
    final isReady =
        (claim?.maySound ?? false) && _engineState?.phase == PlayerPhase.ready;
    return isReady
        ? PlaybackSlotState$Playing(
            item,
            speed: speed,
            repeat: repeat,
            order: order,
            position: position,
            duration: duration,
            buffered: buffered,
            hasNext: hasNext,
            hasPrevious: hasPrevious,
          )
        : PlaybackSlotState$Loading(
            item,
            speed: speed,
            repeat: repeat,
            order: order,
            position: position,
            duration: duration,
            buffered: buffered,
            hasNext: hasNext,
            hasPrevious: hasPrevious,
          );
  }

  // --- The user ---

  void play() {
    if (_wantsPlay) return;
    if (_isHere) {
      if (!claimSound()) return;
      _fadeIn = _fades.resume;
    } else if (!_isAsking && !_waitsForDownload) {
      unawaited(_ask());
    }
    _wantsPlay = true;
    _comesBack = false;
    if (_isHere) _sound();
  }

  void pause() {
    if (_comesBack) {
      _comesBack = false;
      claim?.fallSilent();
      return;
    }
    if (!_wantsPlay || failure != null) return;
    final over = _pauseFade;
    _wantsPlay = false;
    slot._scan = null;
    setSpeed();
    if (over == Duration.zero) {
      _engine?.pause();
    } else {
      _engine?.setVolume(0, over: over);
      _pausing = Timer(over, () {
        _pausing = null;
        _engine?.pause();
      });
    }
    claim?.fallSilent();
  }

  Duration get _pauseFade {
    final fade = _fades.pause;
    if (fade == Duration.zero || !_isMoving) return Duration.zero;
    final fades = _player.policy.fades;
    final duration = _engineState?.duration;
    if (duration != null && duration - position < fades.pauseNeeds) {
      return Duration.zero;
    }
    return fades.pauseNeedsForeground && !_player._isInForeground()
        ? Duration.zero
        : fade;
  }

  void seekTo(Duration position) {
    if (_engine case final engine?) {
      _wasHeard = _hasSounded;
      _endStretch();
      engine.seekTo(position);
      _soundsFrom = position;
      listen();
    } else {
      _startAt = position;
    }
  }

  void hold({required bool pauses}) {
    _isHeld = pauses;
    if (pauses) _stand();
  }

  void release() {
    if (!_isHeld) return;
    _isHeld = false;
    _sound();
  }

  /// How long it is, as far as anyone knows.
  Duration? get duration => _engineState?.duration ?? _length ?? item.duration;

  /// The speed chosen, or 1 while the item is not one to take it.
  double get speed => _player.policy.speeds.appliesTo(slot.kind, duration)
      ? slot._speeds.speed
      : 1;

  void setSpeed() {
    final next = slot._scan ?? speed;
    if (next == _speedSet) return;
    _speedSet = next;
    _engine?.setSpeed(next);
  }

  // --- How far it got ---

  static const Duration _progressCheck = Duration(milliseconds: 250);

  void reach(PlaybackMoment moment) {
    final sink = _player._listened;
    if (sink == null || _isOver) return;
    if (!_told.add(moment)) return;
    if (moment == PlaybackMoment.progressed) _progress?.cancel();
    sink.reached(item, moment);
  }

  /// It sounds: follows how it goes on, until [stopWatching].
  void watch() {
    final toldAll =
        _player._listened == null || _told.contains(PlaybackMoment.progressed);
    if (!toldAll && _progress == null) {
      _soundsFrom = position;
      _progress = Timer.periodic(_progressCheck, (_) {
        if (_isMoving && position > _soundsFrom) {
          reach(PlaybackMoment.progressed);
        }
      });
    }
    final rule = _rule;
    if (rule == null || rule.keeping != PlaybackKeeping.asItPlays) return;
    _keeping ??= Timer.periodic(rule.every, (_) => keepPlace());
  }

  void stopWatching() {
    _progress?.cancel();
    _progress = null;
    _keeping?.cancel();
    _keeping = null;
  }

  // --- Its place ---

  PlaybackPositionRule? get _rule => _player.policy.positions[item.kind];

  /// Has the store keep where it is, or forget it when that is no place to go
  /// on from. [isReplaced] when another item takes the slot.
  void keepPlace({bool isReplaced = false}) {
    final store = _player._store;
    final rule = _rule;
    final length = duration;
    if (store == null || rule == null || length == null) return;
    if (length < rule.from) return;
    if (rule.keeping == PlaybackKeeping.whenReplaced && !isReplaced) return;
    if (rule.keeps(position, length)) {
      store.keepPosition(item.key, position);
    } else {
      store.forgetPosition(item.key);
    }
  }

  // --- What was heard of it ---

  /// Ends the stretch being heard, where it is now.
  void _endStretch() {
    final from = _heardFrom;
    final to = position;
    _heardFrom = null;
    if (from != null && to > from) _heard.add(PlayerTimeRange(from, to));
  }

  /// Starts or ends a stretch, by whether it is heard now.
  void listen() {
    if (_player._heard == null) return;
    final isHeard =
        !_isOver &&
        _wantsPlay &&
        _isMoving &&
        slot._scan == null &&
        (claim?.maySound ?? false);
    if (isHeard) {
      _silence?.cancel();
      _silence = null;
      _heardFrom ??= position;
    } else {
      _endStretch();
      if (_heard.isEmpty) return;
      _silence ??= Timer(_player.policy.reports.afterSilence, reportHeard);
    }
  }

  /// Reports what was heard since the last report, if it is enough.
  void reportHeard() {
    _silence?.cancel();
    _silence = null;
    _endStretch();
    final heard = PlaybackHeard(item, _heard);
    if (_heard.isEmpty || heard.total < _player.policy.reports.atLeast) return;
    _heard.clear();
    _player._heard?.heard(heard);
  }

  // --- Its end ---

  /// From the beginning on the same engine.
  void startOver() => _engine
    ?..seekTo(Duration.zero)
    ..play();

  /// Paused at its beginning, holding nothing.
  void rest() {
    _wasHeard = true;
    _wantsPlay = false;
    _dropEngine();
    _startAt = Duration.zero;
    claim?.giveUp();
    claim = null;
  }

  /// It is no longer the slot's. What sounds fades over [fade].
  /// [isReplaced] when another item takes its place.
  void end(Duration fade, {bool isReplaced = false}) {
    if (_isOver) return;
    stopWatching();
    keepPlace(isReplaced: isReplaced);
    reportHeard();
    final fades = _isMoving && _pausing == null && fade > Duration.zero;
    _isOver = true;
    _watchDownload(watches: false);
    if (fades) {
      final engine = _engine!;
      engine.state.removeListener(_engineChanged);
      _Tail(_player, engine, _lease, fade);
      _engine = null;
      _lease = null;
    }
    _dropEngine();
    unawaited(_lease?.release());
    claim?.giveUp();
    claim = null;
  }

  void _fail(PlaybackProblem problem, [Object? error]) {
    _startAt = position;
    failure = (problem, error);
    _isHeld = false;
    _dropEngine();
    claim?.giveUp();
    claim = null;
    slot._show();
  }

  void _dropEngine() {
    _pausing?.cancel();
    _pausing = null;
    final engine = _engine;
    if (engine == null) return;
    _engine = null;
    engine.state.removeListener(_engineChanged);
    engine.pause();
    // Not inside the call that told of its end.
    scheduleMicrotask(engine.dispose);
  }

  // --- Its bytes ---

  /// Starts it: at once, or once its file is here.
  void open() {
    if (needsWhole) {
      unawaited(_ask());
    } else {
      _isHere = true;
      if (_player.policy.stopsWithItsDownload) _watchDownload(watches: true);
      _sound();
    }
  }

  /// Plays it if its file is here whole, or has it fetched. With [isFetched]
  /// it was: a file that is still not here will not come.
  Future<void> _ask({bool isFetched = false}) async {
    final transfers = _player._transfers!;
    final bool isHere;
    _isAsking = true;
    try {
      final lease = await transfers.leaseFile(item.media);
      if (_isOver) return unawaited(lease?.release());
      _lease = lease;
      // A keeper without files, as in a browser, answers with the bytes.
      isHere = lease != null || await transfers.readBytes(item.media) != null;
    } on Object catch (error, stackTrace) {
      PolicySharedPlayer._fileNotAsked(error, stackTrace, isAhead: false);
      if (_isOver) return;
      _waitsForDownload = false;
      return _fail(PlaybackProblem.missing, error);
    } finally {
      _isAsking = false;
    }
    if (_isOver) return;
    if (isHere) {
      _waitsForDownload = false;
      _arrived();
    } else if (isFetched) {
      _waitsForDownload = false;
      _fail(PlaybackProblem.missing);
    } else {
      _waitsForDownload = true;
      transfers.download(item.media);
      _watchDownload(watches: true);
      // Transfers that start nothing tell of nothing: without this look it
      // would load for ever.
      _downloadChanged();
    }
  }

  void _arrived() {
    _isHere = true;
    // A paused one takes neither the sound nor an engine.
    if (!_wantsPlay) return;
    if (!claimSound()) return slot._leave();
    _sound();
    slot._show();
  }

  void _watchDownload({required bool watches}) {
    final transfer = _player._transfers?.watch(item.media);
    if (watches == _watchesDownload || transfer == null) return;
    _watchesDownload = watches;
    if (watches) {
      transfer.addListener(_downloadChanged);
    } else {
      transfer.removeListener(_downloadChanged);
    }
  }

  void _downloadChanged() {
    switch (_player._transfers!.watch(item.media).value) {
      case AssetTransfer$None() when _waitsForDownload && !_isAsking:
        unawaited(_ask(isFetched: true));
      case AssetTransfer$Failed() when _waitsForDownload:
        _waitsForDownload = false;
        _fail(PlaybackProblem.missing);
      case AssetTransfer$AwaitingUser()
          when _waitsForDownload || _player.policy.stopsWithItsDownload:
        slot._leave();
      default:
        break;
    }
  }

  // --- Its claim ---

  /// Has a claim it can sound with: the one it has, or a new one. False when
  /// that is refused, which is told; it keeps the one it had.
  bool claimSound() {
    final before = claim;
    if (before != null && before.servesFor(item.kind)) {
      before
        ..owner = this
        ..sound();
      return true;
    }
    final own = before?.owner;
    // Whatever it is told now comes of its successor.
    before?.owner = null;
    final filed = _Claim(item.kind, this);
    filed.handle = _player._arbiter.file(
      SoundClaim(item.kind),
      onVerdict: (verdict) => filed.owner?._obey(verdict),
      onOutput: (output) => filed.owner?._moveTo(output),
    );
    if (filed.handle.verdict case SoundVerdict$Refused(:final reason)) {
      before?.owner = own;
      _player._refuse(item, _problemOf(reason));
      return false;
    }
    claim = filed;
    // The new one holds by now, or waits for this.
    before?.giveUp();
    return true;
  }

  static PlaybackProblem _problemOf(SoundRefusal reason) => switch (reason) {
    SoundRefusal.callInProgress => PlaybackProblem.callInProgress,
    SoundRefusal.microphoneTaken => PlaybackProblem.microphoneTaken,
    SoundRefusal.activationFailed => PlaybackProblem.activationFailed,
  };

  void _obey(SoundVerdict verdict) {
    // Told while the slot is still another's: it is read once it starts.
    if (!identical(slot._now, this)) return;
    switch (verdict) {
      case SoundVerdict$Wait():
        _stand();
      case SoundVerdict$GoOn(playing: false):
        _comesBack = false;
        _wantsPlay = false;
        claim?._isSilent = true;
        _stand();
      case SoundVerdict$GoOn(:final fade) ||
          SoundVerdict$GoOnAtLevel(:final fade):
        if (_comesBack) {
          _comesBack = false;
          _wantsPlay = true;
        }
        _sound(over: fade);
      case SoundVerdict$Pause(:final after):
        final wasOn = _wantsPlay || _comesBack;
        _comesBack = wasOn && after == SoundAfter.comesBackPlaying;
        _wantsPlay = false;
        _stand();
        claim?.obeyed(wasHeard: wasOn);
      case SoundVerdict$Stop(:final fade):
        claim?.obeyed(wasHeard: true);
        return slot._leave(fade: fade);
      case SoundVerdict$Refused(:final reason):
        claim = null;
        final problem = _problemOf(reason);
        if (_hasSounded) {
          _wantsPlay = false;
          _comesBack = false;
          _stand();
        } else {
          slot._leave(fade: Duration.zero);
        }
        _player._refuse(item, problem);
    }
    slot._show();
  }

  void _moveTo(SoundOutput output) {
    _engine?.setOutput(output);
    if (_player._routes.earGain != 0) setVolume();
    if (output is! SoundOutput$Earpiece) return;
    final routes = _player._routes;
    if (position < routes.restartsUnder) seekTo(Duration.zero);
    // Not what a recording or a phone call keeps paused.
    if (routes.playsAtEar &&
        identical(slot._now, this) &&
        (claim?.maySound ?? false)) {
      play();
    }
    slot._show();
  }

  // --- Its engine ---

  double get _loudness {
    final volume = _player._volume.value;
    if (volume.isMuted) return 0;
    final rule = _player.policy.volume;
    final loudest = rule.loudestOf(item.kind);
    final level = volume.level > loudest ? loudest : volume.level;
    final claim = this.claim;
    final share = (rule.gainOf(level) * (claim?.level ?? 1)).clamp(0, loudest);
    if (claim == null) return share.toDouble();
    return share * _player._routes.gainOf(claim.handle.output);
  }

  double get _loudest =>
      math.max(1, _player.policy.volume.loudestOf(item.kind)) *
      math.max(1, _player._routes.gainOf(const SoundOutput.earpiece()));

  /// Whether the engine is to be on now.
  bool get _isToSound =>
      _wantsPlay && !_isHeld && _isHere && (claim?.maySound ?? false);

  /// Brings the engine to the volume of now, unless it is on its way out.
  void setVolume() {
    if (_pausing == null) _engine?.setVolume(_loudness);
  }

  /// Stops the engine now, whatever it was doing.
  void _stand() {
    _pausing?.cancel();
    _pausing = null;
    _engine?.pause();
  }

  /// Sounds, if it is to and may. The way to its volume takes [over], or the
  /// way in that is still to be made.
  void _sound({Duration over = Duration.zero}) {
    final claim = this.claim;
    if (_isOver || !_isHere || !_wantsPlay || claim == null) return;
    final engine = _engine ?? _makeEngine();
    claim.handle.outputId = engine.soundOutput;
    if (_isHeld || !claim.maySound) return;
    // Playing one that ended would start it over.
    if (slot._awaited == PlaybackStep.ended) return;
    final fadesOut = _pausing != null;
    _pausing?.cancel();
    _pausing = null;
    if (_fadeIn == Duration.zero) {
      engine.setVolume(_loudness, over: over);
    } else {
      // One that still fades out turns round where it is.
      if (!fadesOut) engine.setVolume(0);
      _comeIn();
    }
    engine.play();
  }

  // The way in starts once there is something to hear.
  void _comeIn() {
    if (_fadeIn == Duration.zero || _engineState?.phase != PlayerPhase.ready) {
      return;
    }
    _engine!.setVolume(_loudness, over: _fadeIn);
    _fadeIn = Duration.zero;
  }

  PlaybackLevelRule? get _levelRule {
    final rule = _player.policy.level;
    return rule != null && rule.kinds.contains(item.kind) ? rule : null;
  }

  /// Reads the level of its sound, if somebody listens to it.
  void tapSound() {
    final rule = _levelRule;
    final engine = _engine;
    if (rule == null || engine is! SoundTapEngine) return;
    engine.tapSound(
      slot._level._isRead
          ? PlayerSoundTap(
              every: rule.every,
              samples: rule.samples,
              onSound: (sound) {
                // One that fades out behind the next is not the slot's.
                if (!identical(slot._now, this)) return;
                if (slot._state.value is! PlaybackSlotState$Playing) return;
                final level = rule.levelOf(sound);
                slot._level.pace.took(level);
                slot._level.value = level;
              },
            )
          : null,
    );
  }

  PlayerEngine _makeEngine() {
    final policy = _player.policy;
    final engine = _engine = backend.create(
      item.media,
      use: PlayerEngineUse(
        hasPicture: item.kind == SoundKind.roundMessage,
        playsInBackground: policy.inBackground.contains(item.kind),
        pitchWhenFaster: policy.pitchWhenFaster,
        loudest: _loudest,
        tapsSound: _levelRule != null,
      ),
    );
    if (!_wasHeard) _fadeIn = _fades.start;
    _speedSet = null;
    _wasOn = false;
    tapSound();
    setSpeed();
    engine
      ..setVolume(_loudness)
      ..setOutput(claim!.handle.output)
      ..state.addListener(_engineChanged)
      ..prepare(startAt: _startAt);
    return engine;
  }

  void _engineChanged() {
    final state = _engineState;
    if (state == null || _isOver) return;
    claim?.handle.outputId = _engine!.soundOutput;
    if (state.duration case final length? when length != _length) {
      _length = length;
      setSpeed();
    }
    final isNewRefusal = state.isRefused && !_wasRefused;
    _wasRefused = state.isRefused;
    if (isNewRefusal) return claim?.handle.answer(SoundAnswer.refused);
    if (state.phase == PlayerPhase.failed) {
      return _fail(PlaybackProblem.unplayable, state.error);
    }
    if (state.phase == PlayerPhase.ended && _wantsPlay) {
      reach(PlaybackMoment.progressed);
      return slot._ended(this);
    }
    if (_wantsPlay && state.playing) _comeIn();
    final wasOn = _wasOn;
    _wasOn = state.playing;
    // The system paused or played it by itself, for a key or a button of its
    // own: that is its user's, and sounds only with a verdict too.
    if (wasOn && !state.playing && _isToSound) return slot.pause();
    if (!wasOn && state.playing && !_isToSound) {
      _stand();
      return slot.play();
    }
    slot._show();
  }
}

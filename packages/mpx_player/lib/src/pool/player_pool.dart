import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/backend/player_backend.dart';
import 'package:mpx_player/src/frames/player_frame_reader.dart';
import 'package:mpx_player/src/player/player_diagnostics.dart';
import 'package:mpx_player/src/player/player_state.dart';
import 'package:mpx_player/src/player/player_trace.dart';

/// How many players may hold an engine at once: [active] that play and
/// [prepared] more kept warm (a decoder and a first buffer, not playing).
///
/// The feed and the viewer fill it; the device class and the platform's count
/// of decoder instances bound it. The default is the pager's: one playing and
/// two prepared.
@immutable
final class PlayerBudget {
  /// Creates a budget.
  const PlayerBudget({this.active = 1, this.prepared = 2})
    : assert(active >= 1, 'At least one player may play.'),
      assert(prepared >= 0, 'A prepared count is not negative.');

  /// How many players may play at once. Playing one more pauses the coldest
  /// player that plays.
  final int active;

  /// How many more players may hold an engine without playing.
  final int prepared;

  /// How many engines may be held at once.
  int get capacity => active + prepared;

  @override
  bool operator ==(Object other) =>
      other is PlayerBudget &&
      other.active == active &&
      other.prepared == prepared;

  @override
  int get hashCode => Object.hash(active, prepared);

  @override
  String toString() => 'PlayerBudget(active: $active, prepared: $prepared)';
}

/// The players of one host, one per [MediaKey], leased by the surfaces that
/// show them.
///
/// A surface takes a [PlayerLease] for a key; every lease of a key shares one
/// player, so a bubble, a feed cell, the viewer and a picture-in-picture
/// window never hold two decoders for one file, and handing a video from one
/// to another keeps its position, its buffer and its sound.
///
/// ## Engines and the budget
///
/// A player holds an engine of the [PlayerBackend] once a lease prepares or
/// plays it. The pool keeps at most [PlayerBudget.capacity] engines and lets
/// at most [PlayerBudget.active] play. Past the capacity it releases the
/// engine of the coldest player that does not play: first players nobody
/// leases, then players no view shows, then the least recently used. A
/// released player keeps its position and settings, and its lease prepares it
/// again from there. Playing one player too many pauses the coldest one that
/// plays.
///
/// When the last lease of a player is released, the player pauses and stays
/// warm, so a surface that takes the key again (the viewer closing back onto
/// its bubble) finds it where it was, until the budget needs its engine.
///
/// ## Hand-off from the software path
///
/// A clip that loops silently in a bubble (the software decoder) opens on
/// the player where the loop is: the surface takes a lease, seeks to the
/// bubble's position and plays. A player without an engine prepares from
/// that position; a warm one seeks there. The surface shows the bubble's
/// frame as the `PlayerView`'s stand-in until the engine reports its first
/// frame, so nothing flashes black. On close it reads [PlayerLease.position]
/// for the bubble to continue from, then releases its lease.
///
/// ## Effect chains
///
/// A lease taken with `effects` wishes for an engine with an effect chain,
/// for as long as the lease is held: its [PlayerLease.effects] changes the
/// colours of the frames, live. Every engine the player gets meanwhile has the
/// chain and starts with the values set last, also one made anew after the
/// budget took the last. Platforms cannot put a chain into a running player,
/// so a player that has none is started anew from where it is, once, when the
/// lease prepares or plays it.
///
/// The frames are every lease's, as the player is. With two such leases the
/// newer one's values are drawn. When the last of them is released the frames
/// are untouched at once; the engine keeps its idle chain while a view shows
/// it, and is replaced by a plain one the next time it is prepared off screen.
///
/// A player nobody wished a chain for never has one.
///
/// ## Companions
///
/// A player leased as a companion shows a picture beside the video that plays:
/// the same moment in another quality. It is always silent and plays without
/// pausing anyone, and its engine, which the capacity counts, goes with its
/// last lease: nobody comes back to it.
///
/// ## The sound owner
///
/// A player that is audible (playing, not muted, not at its end) files a claim
/// with the app's [SoundArbiter] and does what the verdicts say; muted players
/// play beside it and file none. It sounds once it may: until then it is asked
/// to play and stands, or plays on in silence. Who pauses whom, what a call,
/// another app or a pulled headset does, and what comes back afterwards are
/// the arbiter's `SoundPolicy`. Under the presets a new audible video pauses
/// the one before.
///
/// A pause by the user, a mute or the end gives the claim up. A claim that is
/// refused pauses the player and is told to [onSoundRefused].
///
/// When the last view of the player that has the sound goes and no other view
/// takes it in the same turn, the host decides what happens
/// ([onSoundOwnerLeftScreen]: pause, or picture in picture); without a host
/// decision it pauses.
///
/// An app that sounds in other ways too gives the pool its own arbiter.
/// Without one the pool has its backend's ([PlayerBackend.arbiter]), for an app
/// whose only sound is its videos.
///
/// ## Picture in picture
///
/// [startPictureInPicture] moves a player that holds an engine into the
/// platform's window ([PlayerBackend.pictureInPicture]). While the window is
/// up the player counts as shown: the budget spares it and leaving the
/// screen does not fire. When the user closes the window and no view shows
/// the player, the sound owner's host decides again, as above. A host that
/// picks picture in picture over pausing calls [startPictureInPicture] from
/// [onSoundOwnerLeftScreen].
///
/// Single-threaded: every call is on the UI isolate.
final class PlayerPool {
  /// Creates a pool over [backend] whose players sound as [arbiter] says. The
  /// pool does not own it.
  PlayerPool({
    required PlayerBackend backend,
    SoundArbiter? arbiter,
    PlayerBudget budget = const PlayerBudget(),
    this.onSoundOwnerLeftScreen,
    this.onSoundRefused,
  }) : _backend = backend,
       _givenArbiter = arbiter,
       _budget = budget {
    backend.pictureInPicture.active.addListener(_onPictureInPicture);
  }

  final PlayerBackend _backend;
  final SoundArbiter? _givenArbiter;
  // The backend's is made with the first player that sounds.
  late final SoundArbiter _arbiter = _givenArbiter ?? _backend.arbiter;
  PlayerBudget _budget;
  final Map<MediaKey, _Player> _players = {};
  int _uses = 0;
  bool _disposed = false;

  /// Told the key of the sound owner when no view shows it any more, so the
  /// host pauses it or moves it to picture in picture. Null pauses it.
  final void Function(MediaKey key)? onSoundOwnerLeftScreen;

  /// Told that a player may not sound, and why; it is paused by then. The host
  /// shows the reason on the surface that played it.
  final void Function(MediaKey key, SoundRefusal reason)? onSoundRefused;

  // The players that have a claim, the newest last.
  final List<_Player> _claimants = [];

  final ValueNotifier<MediaKey?> _pictureInPicture = ValueNotifier(null);
  _Player? _inPictureInPicture;

  /// The key of the player in the picture-in-picture window, or null.
  ValueListenable<MediaKey?> get pictureInPicture => _pictureInPicture;

  /// Moves the player of [key] into the platform's picture-in-picture
  /// window. Returns false when the platform has none or the player holds no
  /// engine; true when the window was asked for ([pictureInPicture] follows
  /// once it is up).
  bool startPictureInPicture(MediaKey key) {
    final pip = _backend.pictureInPicture;
    final player = _players[key];
    final engine = player?._engine;
    if (_disposed || !pip.isSupported || player == null || engine == null) {
      return false;
    }
    if (!player.holdsEngine) return false;
    player.touch();
    pip.start(engine);
    return true;
  }

  /// Closes the picture-in-picture window, if one is up.
  void stopPictureInPicture() {
    if (!_disposed) _backend.pictureInPicture.stop();
  }

  // The backend's window changed: the player it shows counts as one more
  // view, and the one it stopped showing one fewer.
  void _onPictureInPicture() {
    if (_disposed) return;
    final engine = _backend.pictureInPicture.active.value;
    final shown = engine == null
        ? null
        : _players.values
              .where((player) => identical(player._engine, engine))
              .firstOrNull;
    final previous = _inPictureInPicture;
    if (identical(previous, shown)) return;
    _inPictureInPicture = shown;
    if (shown != null) shown.views++;
    _pictureInPicture.value = shown?.key;
    if (previous != null && !previous.disposed) {
      previous.views--;
      if (previous.views == 0) _viewsGone(previous);
    }
  }

  /// The key of the player that has the sound: the last to become audible, also
  /// while its claim waits or something else paused it for a while. Null when
  /// none has.
  MediaKey? get soundOwner => _claimants.lastOrNull?.key;

  /// How many engines the pool may hold and play.
  PlayerBudget get budget => _budget;
  set budget(PlayerBudget value) {
    if (value == _budget) return;
    _budget = value;
    _enforce();
  }

  /// How many players hold an engine now.
  int get engineCount => _players.values.where((p) => p.holdsEngine).length;

  /// Whether [dispose] has run.
  bool get isDisposed => _disposed;

  /// A lease of the player for [key], created if the pool has none. Taking a
  /// lease makes the player the most recently used.
  ///
  /// With [effects] the lease has an effect chain ([PlayerLease.effects]),
  /// where the platform has them.
  ///
  /// With [isCompanion] the player is one, see above; the first lease of a key
  /// decides.
  ///
  /// Throws a [StateError] after [dispose].
  PlayerLease lease(
    MediaKey key, {
    bool effects = false,
    bool isCompanion = false,
  }) {
    if (_disposed) throw StateError('PlayerPool.lease called after dispose.');
    final player = _players.putIfAbsent(
      key,
      () => _Player(this, key, isCompanion: isCompanion),
    );
    player.leases++;
    player.touch();
    final warmth = !player.holdsEngine
        ? 'cold'
        : player.state.value.firstFrameRendered
        ? 'shown'
        : 'warm';
    PlayerTrace.mark('lease', PlayerTrace.keyId(key), warmth);
    final support = _backend.effects;
    return PlayerLease._(
      player,
      effects && support != AdjustSupport.none
          ? _PlayerEffectChain(player, support)
          : null,
    );
  }

  /// Single frames of [key]'s media: a strip, a cover, the paused picture. It
  /// needs no lease, takes no part in the budget and moves no player; the
  /// caller releases it.
  ///
  /// Throws a [StateError] after [dispose].
  PlayerFrameReader openFrames(MediaKey key) {
    if (_disposed) {
      throw StateError('PlayerPool.openFrames called after dispose.');
    }
    return _backend.openFrames(key);
  }

  /// Releases every engine and gives up every claim. Leases still around go
  /// silent. Idempotent.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _backend.pictureInPicture.active.removeListener(_onPictureInPicture);
    if (_inPictureInPicture != null) _backend.pictureInPicture.stop();
    _inPictureInPicture = null;
    _pictureInPicture.dispose();
    for (final player in [..._claimants]) {
      player.dropClaim();
    }
    for (final player in _players.values) {
      player.dispose();
    }
    _players.clear();
  }

  int _nextUse() => ++_uses;

  // Coldest first: unleased, then unshown, then least recently used.
  static int _byWarmth(_Player a, _Player b) {
    final leased = (a.leases > 0 ? 1 : 0) - (b.leases > 0 ? 1 : 0);
    if (leased != 0) return leased;
    final shown = (a.views > 0 ? 1 : 0) - (b.views > 0 ? 1 : 0);
    if (shown != 0) return shown;
    return a.lastUse - b.lastUse;
  }

  // Brings the engines and the playing players back inside the budget,
  // sparing [keep], the player that just asked for its engine or to play.
  void _enforce({_Player? keep}) {
    if (_disposed) return;
    final playing =
        _players.values.where((p) => p.isPlaying && !p.isCompanion).toList()
          ..sort(_byWarmth);
    while (playing.length > _budget.active) {
      final coldest = playing.firstWhere(
        (p) => !identical(p, keep),
        orElse: () => playing.first,
      );
      playing.remove(coldest);
      coldest.pause();
    }
    final holding = _players.values.where((p) => p.holdsEngine).toList()
      ..sort(_byWarmth);
    var excess = holding.length - _budget.capacity;
    for (final player in holding) {
      if (excess <= 0) break;
      if (identical(player, keep) || player.isPlaying) continue;
      player.releaseEngine();
      if (player.leases == 0) _forget(player);
      excess--;
    }
  }

  // Videos whose decoder was busy while they were off screen: not prepared
  // ahead again until a view shows them or they are played. Without this a
  // viewer's neighbours would ask the hardware for a decoder at every page,
  // be refused and let go, over and over (only the
  // item shown is prepared).
  final Set<MediaKey> _busyOffScreen = {};

  // Lets go of the engine of every player no view shows, but [except]:
  // what a player on screen does when no decoder is free. A player that
  // plays off screen (sound in the background) keeps its engine.
  void _releaseUnshown({required _Player except}) {
    for (final player in [..._players.values]) {
      if (identical(player, except) ||
          player.views > 0 ||
          player.isPlaying ||
          player._engine == null) {
        continue;
      }
      player.releaseEngine();
      if (player.leases == 0) _forget(player);
    }
  }

  // --- Sound ----------------------------------------------------------------

  // Called whenever [player]'s audibility may have changed: a command, an
  // engine state, a pause by the budget. An audible player files a claim; one
  // that went quiet gives it up, unless a verdict paused it and it is due back.
  void _soundChanged(_Player player) {
    if (_disposed || player.disposed) return;
    if (player.isAudible) {
      if (!player.hasClaim) player.fileClaim();
    } else if (!player.isPausedByVerdict) {
      player.dropClaim();
    }
  }

  // [player] was paused or muted by a command, not by a verdict: it does not
  // come back.
  void _quietedByCommand(_Player player) {
    if (player.isPausedByVerdict) player.dropClaim();
    _soundChanged(player);
  }

  // The last view of [player] went. If no view takes it in the same turn (a
  // hand-off from the bubble to the viewer detaches one and attaches the
  // other within one frame) and it still owns the sound, the host decides.
  void _viewsGone(_Player player) {
    if (!player.hasClaim) return;
    scheduleMicrotask(() {
      if (_disposed || !player.hasClaim || player.views > 0) return;
      if (!player.isAudible) return;
      final decide = onSoundOwnerLeftScreen;
      if (decide != null) {
        decide(player.key);
      } else {
        player.pause();
      }
    });
  }

  void _forget(_Player player) {
    if (player.isCompanion) _busyOffScreen.remove(player.key);
    if (identical(_players[player.key], player)) _players.remove(player.key);
    player.dispose();
  }
}

/// One surface's hold on the player of [key], from `PlayerPool.lease` until
/// [release].
///
/// Commands go to the player every lease of the key shares: a pause from one
/// surface pauses them all. Commands work before the player holds an engine
/// and are applied when it gets one. After [release] the lease is silent:
/// commands do nothing.
final class PlayerLease {
  PlayerLease._(this._player, this._chain) {
    if (_chain case final chain?) _player.chains.add(chain);
  }

  final _Player _player;
  final _PlayerEffectChain? _chain;
  bool _released = false;

  /// Which media.
  MediaKey get key => _player.key;

  /// The player's state, shared by every lease of the key.
  ValueListenable<PlayerState> get state => _player.state;

  /// The playhead now; read it when painting. A player without an engine
  /// answers the position it will prepare from.
  Duration get position => _player.position;

  /// The effect chain the lease was taken with; null without one, or where the
  /// platform has none. It is silent once the lease is released.
  VideoEffectChain? get effects => _chain;

  /// How many views show the player, through any lease.
  int get viewCount => _player.views;

  /// Whether [release] has run.
  bool get isReleased => _released;

  bool get _live => !_released && !_player.disposed;

  /// Takes an engine and fills its first buffer without playing.
  void prepare() {
    if (_live) _player.prepare();
  }

  /// Plays, preparing first if needed.
  void play() {
    if (_live) _player.play();
  }

  /// Pauses.
  void pause() {
    if (_live) _player.pause();
  }

  /// Moves the playhead to [position].
  void seekTo(Duration position) {
    if (_live) _player.seekTo(position);
  }

  /// Sets the playback rate.
  void setSpeed(double speed) {
    if (_live) _player.setSpeed(speed);
  }

  /// Sets whether a pass that ends starts again.
  void setLooping({required bool looping}) {
    if (_live) _player.setLooping(looping: looping);
  }

  /// Sets the audio volume, 0 to 1.
  void setVolume(double volume) {
    if (_live) _player.setVolume(volume);
  }

  /// Records that a view shows the player until the returned attachment is
  /// detached. Shown players are the last the budget releases.
  PlayerViewAttachment attachView() {
    if (!_live) return PlayerViewAttachment._(null);
    final player = _player..touch();
    player.views++;
    // Shown, a video whose decoder was busy off screen may prepare again,
    // and one asked to prepare before its view attached prepares now.
    if (player.pool._busyOffScreen.remove(player.key)) player._viewAttached();
    return PlayerViewAttachment._(() {
      player.views--;
      if (player.views == 0 && !player.disposed) player.pool._viewsGone(player);
    });
  }

  /// Gives the lease back. The last lease of a player pauses it; the player
  /// stays warm until the budget needs its engine. Idempotent.
  void release() {
    if (_released) return;
    _released = true;
    _chain?._end();
    if (!_player.disposed) _player.leaseReleased();
  }
}

/// A view's claim that it shows a player, from `PlayerLease.attachView` until
/// [detach].
final class PlayerViewAttachment {
  PlayerViewAttachment._(this._onDetach);

  void Function()? _onDetach;

  /// Whether [detach] has run.
  bool get isDetached => _onDetach == null;

  /// Gives the claim back. Idempotent.
  void detach() {
    final onDetach = _onDetach;
    _onDetach = null;
    onDetach?.call();
  }
}

// --- Internals --------------------------------------------------------------

/// The chain of one lease: its values, drawn by whatever engine the player has.
final class _PlayerEffectChain implements VideoEffectChain {
  _PlayerEffectChain(this._player, this.support);

  final _Player _player;
  final ValueNotifier<AdjustPart?> _adjust = ValueNotifier(null);
  bool _ended = false;

  @override
  final AdjustSupport support;

  @override
  ValueListenable<AdjustPart?> get adjust => _adjust;

  @override
  void setAdjust(AdjustPart? adjust) {
    if (_ended || _player.disposed) return;
    final drawn = adjust == null ? null : support.of(adjust);
    final next = drawn == null || drawn.isIdentity ? null : drawn;
    if (next == _adjust.value) return;
    _adjust.value = next;
    _player.drawEffects();
  }

  void _end() {
    _ended = true;
    _player.chains.remove(this);
    if (!_player.disposed) _player.drawEffects();
  }
}

final class _Player {
  _Player(this.pool, this.key, {required this.isCompanion})
    : state = ValueNotifier(
        isCompanion ? const PlayerState(volume: 0) : const PlayerState(),
      );

  final PlayerPool pool;
  final MediaKey key;
  final bool isCompanion;
  final ValueNotifier<PlayerState> state;

  PlayerEngine? _engine;
  // Whether [_engine] was made with an effect chain.
  bool _engineHasEffects = false;

  /// The chains of the leases that wish for one, the newest last.
  final List<_PlayerEffectChain> chains = [];

  // Where the next engine starts: the last engine's position when it was
  // released, or a seek made without an engine.
  Duration _resumeAt = Duration.zero;
  int leases = 0;
  int views = 0;
  int lastUse = 0;
  bool disposed = false;

  bool get holdsEngine => _engine != null && state.value.holdsEngine;

  bool get isPlaying => _engine != null && state.value.playing;

  // Asked to play, not muted and not at its end: the player is heard, or will
  // be once it may.
  bool get isAudible =>
      isPlaying &&
      state.value.volume > 0 &&
      (_playWaits || state.value.phase != PlayerPhase.ended);

  // --- The claim ---

  SoundHandle? _claim;
  // Whether the claim lets it sound, and how loud.
  bool _maySound = false;
  double _level = 1;

  // Whether it is asked to play and its engine is not yet: the claim waits. An
  // engine that played muted when it became audible plays on in silence.
  bool _playWaits = false;

  // What the host set; the engine's is lower under a duck, and none while the
  // claim waits.
  late double _volume = state.value.volume;

  bool get hasClaim => _claim != null;

  /// Whether a verdict paused it for a while.
  bool isPausedByVerdict = false;

  void fileClaim() {
    late final SoundHandle claim;
    var isFiled = false;
    pool._claimants.add(this);
    claim = _claim = pool._arbiter.file(
      const SoundClaim(SoundKind.videoSound),
      onVerdict: (verdict) {
        if (isFiled && identical(_claim, claim)) _obey(verdict);
      },
    );
    isFiled = true;
    // Whoever heard of the one before it pausing may have paused this one.
    if (!isAudible) return dropClaim();
    claim.outputId = _engine?.soundOutput;
    _obey(claim.verdict);
  }

  void dropClaim() {
    final claim = _claim;
    if (claim == null) return;
    _claim = null;
    _maySound = false;
    _level = 1;
    isPausedByVerdict = false;
    pool._claimants.remove(this);
    _setEngineVolume();
    claim.dispose();
  }

  void _obey(SoundVerdict verdict) {
    switch (verdict) {
      case SoundVerdict$Wait():
        _maySound = false;
        _setEngineVolume();
      case SoundVerdict$GoOn(playing: false):
        dropClaim();
      case SoundVerdict$GoOn():
        _sound(1);
      case SoundVerdict$GoOnAtLevel(:final level):
        _sound(level);
      case SoundVerdict$Pause(after: SoundAfter.nothing) || SoundVerdict$Stop():
        _pauseEngine();
        dropClaim();
      case SoundVerdict$Pause():
        isPausedByVerdict = true;
        _pauseEngine();
        _claim?.answer(SoundAnswer.done);
      case SoundVerdict$Refused(:final reason):
        _pauseEngine();
        dropClaim();
        pool.onSoundRefused?.call(key, reason);
    }
  }

  void _sound(double level) {
    _maySound = true;
    _level = level;
    _setEngineVolume();
    if (isPausedByVerdict) {
      isPausedByVerdict = false;
      play();
    } else if (state.value.playing) {
      // Also one that plays: the platform may have paused it ahead of a verdict
      // that lets it go on.
      _playWaits = false;
      _engine?.play();
    }
  }

  // Whether the engine may play as it is asked to.
  bool get _mayPlay => _maySound || !isAudible;

  double get _engineVolume =>
      _claim != null && !_maySound ? 0 : _volume * _level;

  void _setEngineVolume() {
    final engine = _engine;
    if (engine != null && engine.state.value.volume != _engineVolume) {
      engine.setVolume(_engineVolume);
    }
  }

  // --- The engine ---

  Duration get position => _engine?.position ?? _resumeAt;

  void touch() => lastUse = pool._nextUse();

  PlayerEngine _ensureEngine() {
    final current = _engine;
    final failed = current?.state.value.phase == PlayerPhase.failed;
    if (current != null && !failed) {
      if (_fits) return current;
      PlayerDiagnostics.log(
        'pool: $key starts anew ${chains.isEmpty ? 'without' : 'with'} an '
        'effect chain',
      );
      _resumeAt = current.position;
      _dropEngine(current);
    } else if (current != null) {
      PlayerDiagnostics.log('pool: $key drops its failed engine for a new one');
      _dropEngine(current);
    }
    final wish = state.value;
    _engineHasEffects = chains.isNotEmpty;
    final engine = pool._backend.create(key, withEffects: _engineHasEffects);
    if (_engineHasEffects) engine.setAdjust(_effects);
    engine
      ..setSpeed(wish.speed)
      ..setLooping(looping: wish.looping)
      ..setVolume(_engineVolume)
      ..prepare(startAt: _resumeAt);
    _engine = engine;
    _isRefused = false;
    if (wish.playing) {
      _playWaits = !_mayPlay;
      if (!_playWaits) engine.play();
    }
    engine.state.addListener(_mirror);
    _mirror();
    pool._enforce(keep: this);
    return engine;
  }

  // Whether the engine is made the way the leases want it. A chain nobody
  // wishes for any more is kept by a player that is seen or heard: starting
  // it anew would show or sound.
  bool get _fits =>
      _engineHasEffects == chains.isNotEmpty ||
      (_engineHasEffects && (views > 0 || isPlaying));

  AdjustPart? get _effects => chains.lastOrNull?._adjust.value;

  /// Hands the values of the newest chain to the engine.
  void drawEffects() {
    if (_engineHasEffects) _engine?.setAdjust(_effects);
  }

  // An engine's state as the player's: what the host asked for, though the
  // engine waits to sound or sounds lower.
  PlayerState _shown(PlayerState engine) =>
      engine.copyWith(playing: _playWaits || engine.playing, volume: _volume);

  void _mirror() {
    final engine = _engine;
    if (engine == null || disposed) return;
    final next = _shown(engine.state.value);
    _claim?.outputId = engine.soundOutput;
    if (next.phase == PlayerPhase.failed && next.error is PlayerDecoderBusy) {
      // Handled after the engine's own notification: the engine may go.
      scheduleMicrotask(() {
        if (!disposed && identical(_engine, engine)) _decoderBusy();
      });
      return;
    }
    if (next.phase == PlayerPhase.ready) _busyRetried = false;
    state.value = next;
    final isNewRefusal = next.isRefused && !_isRefused;
    _isRefused = next.isRefused;
    if (isNewRefusal) _claim?.answer(SoundAnswer.refused);
    pool._soundChanged(this);
  }

  // Whether the engine's last play was refused, and the claim told so.
  bool _isRefused = false;

  // Whether this player already started again after its decoder was busy:
  // once, until it is ready.
  bool _busyRetried = false;

  // No decoder was free for this player. One on screen gets the decoders of
  // the players off screen and starts again, once; one off screen (a page
  // prepared ahead) lets its engine go and waits, unprepared, until it is
  // shown. Neither shows the failure: the device plays the video.
  void _decoderBusy() {
    final engine = _engine;
    if (engine == null) return;
    if (views > 0 && !_busyRetried) {
      _busyRetried = true;
      PlayerDiagnostics.log(
        'pool: no decoder free for $key on screen; the players off screen '
        'let theirs go and it starts again',
      );
      pool._releaseUnshown(except: this);
      _resumeAt = engine.position;
      _dropEngine(engine);
      _ensureEngine();
      return;
    }
    if (views == 0) {
      PlayerDiagnostics.log(
        'pool: no decoder free for $key off screen; it waits to be shown',
      );
      pool._busyOffScreen.add(key);
      _resumeAt = engine.position;
      _dropEngine(engine);
      if (!disposed) state.value = state.value.released();
      pool._soundChanged(this);
      return;
    }
    // On screen and started again already: it does fail.
    state.value = _shown(engine.state.value);
    pool._soundChanged(this);
  }

  void prepare() {
    touch();
    // Prepared ahead (no view shows it), a video whose decoder was busy
    // waits to be shown.
    if (views == 0 && pool._busyOffScreen.contains(key)) {
      _preparesWhenShown = true;
      return;
    }
    _ensureEngine();
  }

  // Whether a prepare waited for a view: a page's session prepares as the
  // page lands, before its view attaches.
  bool _preparesWhenShown = false;

  // A view shows this player, whose decoder was busy off screen. Deferred:
  // a view attaches while it builds, and the engine's first state would
  // rebuild it then.
  void _viewAttached() {
    if (!_preparesWhenShown) return;
    _preparesWhenShown = false;
    scheduleMicrotask(() {
      if (!disposed && views > 0 && _engine == null) _ensureEngine();
    });
  }

  void play() {
    touch();
    pool._busyOffScreen.remove(key);
    _preparesWhenShown = false;
    // Paused by a verdict, it does not sound again by itself: it files anew.
    if (isPausedByVerdict) dropClaim();
    // Before the engine is asked for: its first state is read as the player's.
    _playWaits = true;
    state.value = state.value.copyWith(playing: true);
    final engine = _ensureEngine();
    pool
      .._enforce(keep: this)
      .._soundChanged(this);
    if (disposed || !_playWaits || !_mayPlay) return;
    _playWaits = false;
    engine.play();
    // From its end it starts over, and is heard from now on.
    pool._soundChanged(this);
  }

  void pause() {
    _pauseEngine();
    pool._quietedByCommand(this);
  }

  // Pauses without saying that it was a command: a verdict pauses this way.
  void _pauseEngine() {
    _playWaits = false;
    _engine?.pause();
    if (!disposed) state.value = state.value.copyWith(playing: false);
  }

  void seekTo(Duration position) {
    touch();
    final engine = _engine;
    if (engine == null) {
      _resumeAt = position.isNegative ? Duration.zero : position;
    } else {
      engine.seekTo(position);
    }
  }

  void setSpeed(double speed) {
    touch();
    _engine?.setSpeed(speed);
    if (_engine == null) state.value = state.value.copyWith(speed: speed);
  }

  void setLooping({required bool looping}) {
    touch();
    _engine?.setLooping(looping: looping);
    if (_engine == null) state.value = state.value.copyWith(looping: looping);
  }

  void setVolume(double volume) {
    if (isCompanion) return;
    touch();
    _volume = volume.clamp(0, 1).toDouble();
    state.value = state.value.copyWith(volume: _volume);
    _setEngineVolume();
    pool._quietedByCommand(this);
  }

  void leaseReleased() {
    leases--;
    touch();
    if (leases > 0) return;
    pause();
    if (_engine == null || isCompanion) pool._forget(this);
  }

  void releaseEngine() {
    final engine = _engine;
    if (engine == null) return;
    PlayerDiagnostics.log(
      'pool: the budget releases the engine of $key '
      '(leases $leases, views $views, playing $isPlaying)',
    );
    _resumeAt = engine.position;
    _dropEngine(engine);
    if (!disposed) state.value = state.value.released();
    pool._soundChanged(this);
  }

  void _dropEngine(PlayerEngine engine) {
    final pip = pool._backend.pictureInPicture;
    if (identical(pip.active.value, engine)) pip.stop();
    engine.state.removeListener(_mirror);
    engine.dispose();
    _engine = null;
  }

  void dispose() {
    if (disposed) return;
    dropClaim();
    final engine = _engine;
    if (engine != null) _dropEngine(engine);
    disposed = true;
    state.dispose();
  }
}

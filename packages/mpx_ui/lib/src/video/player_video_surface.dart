import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';

/// The [VideoSurface] of an editor over a [PlayerPool]: the pool's player of
/// a key, leased, with single frames of the same media beside it.
///
/// The player is shared with every other lease of the key. A video that plays
/// in a viewer goes on from where it is, on its texture and buffer, and the
/// viewer gets its volume and loop setting back on [release]. The pool stays
/// the app's sound owner: a surface that plays with sound takes it from the
/// video that had it, and pauses when it is no longer shown.
///
/// With `effects` the player gets an effect chain where the platform has one,
/// and [effects] changes the colours of the moving picture. A player already
/// open without one is started anew, from where it is: the viewer behind shows
/// its stand-in for a moment. On [release] the picture is untouched again.
///
/// A range loops by a timer aimed at its end, so a frame or two past the end
/// can show before the playhead is back at the start; [position] never tells
/// of it. The whole video loops in the player itself.
///
/// Whoever makes it calls [release].
final class PlayerVideoSurface implements VideoSurface {
  /// Leases [key]'s player of [pool] and starts to open it.
  ///
  /// [effects] asks for an effect chain: for an editor that changes colours.
  /// A player with one draws every frame once more, also while nothing is
  /// changed.
  PlayerVideoSurface({
    required PlayerPool pool,
    required MediaKey key,
    bool effects = false,
  }) : this._(pool.lease(key, effects: effects), pool.openFrames(key));

  /// Leases [key]'s player as a companion of the video that plays
  /// (`PlayerPool.lease`): a silent picture that is gone once released. It can
  /// tell the frame it stands still on.
  factory PlayerVideoSurface.companion({
    required PlayerPool pool,
    required MediaKey key,
  }) => PlayerVideoSurface._(
    pool.lease(key, effects: true, isCompanion: true),
    pool.openFrames(key),
  );

  PlayerVideoSurface._(this._lease, this.frames) {
    final PlayerState(:volume, :looping) = _lease.state.value;
    _foundVolume = volume;
    _foundLooping = looping;
    // A feed's silent player has no level of its own to come back to.
    _volume = volume > 0 ? volume : 1;
    _lease
      ..setVolume(_volume)
      ..setLooping(looping: true)
      ..prepare();
    // Listened to only now: a player that failed before is replaced by the
    // prepare, and its old failure is not this surface's.
    _lease.state.addListener(_follow);
    _follow();
  }

  final PlayerLease _lease;

  @override
  final PlayerFrameReader frames;

  // What the player was set to, given back on release.
  late final double _foundVolume;
  late final bool _foundLooping;
  late final double _volume;

  final ValueNotifier<VideoSurfaceState> _state = ValueNotifier(
    const VideoSurfaceState.loading(),
  );
  final ValueNotifier<Duration?> _standingAt = ValueNotifier(null);
  VideoTrim? _loop;
  Timer? _atLoopEnd;
  bool _released = false;

  /// How long before the video's own end a range that reaches it turns round.
  /// At the very end the pass would end: the pool gives the sound away and
  /// takes it back, which other apps hear.
  static const Duration _endMargin = Duration(milliseconds: 60);

  /// The shortest wait for the loop's end, about a frame: a player that
  /// starts late or slows down is looked at again after it.
  static const Duration _shortestWait = Duration(milliseconds: 8);

  @override
  ValueListenable<VideoSurfaceState> get state => _state;

  @override
  Duration get position {
    final position = _lease.position;
    final duration = _duration;
    final (start, end) = _range;
    return switch (position) {
      // The turn of a loop comes a moment late.
      _ when _state.value.playing && position > end => end,
      _ when _state.value.playing && position < start => start,
      _ when duration != null && position > duration => duration,
      _ => position,
    };
  }

  @override
  ValueListenable<Duration?> get standingAt => _standingAt;

  /// Null unless it was asked for and the platform's player has one.
  @override
  VideoEffectChain? get effects => _lease.effects;

  @override
  void play() {
    if (_isOver) return;
    _enterLoop();
    _lease.play();
    _follow();
  }

  @override
  void pause() {
    if (_isOver) return;
    _lease.pause();
    _follow();
  }

  @override
  void seekTo(Duration position) {
    if (_isOver) return;
    final (start, end) = _range;
    var target = position.isNegative ? Duration.zero : position;
    if (_duration case final duration? when target > duration) {
      target = duration;
    }
    if (_lease.state.value.playing) {
      if (target < start) target = start;
      if (target > end) target = end;
    }
    _moveTo(target);
    _armLoop();
  }

  @override
  void setLoop(VideoTrim? range) {
    if (_isOver) return;
    _loop = range;
    _lease.setLooping(looping: _isWhole);
    if (_lease.state.value.playing) _enterLoop();
    _armLoop();
  }

  @override
  void setMuted({required bool muted}) {
    if (!_isOver) _lease.setVolume(muted ? 0 : _volume);
  }

  @override
  Widget buildPicture(BuildContext context) => _released
      ? const SizedBox.shrink()
      : SizedBox.expand(
          child: PlayerView(lease: _lease, fit: BoxFit.fill),
        );

  /// Gives the player back as it was found, and lets the frames go.
  /// Idempotent.
  void release() {
    if (_released) return;
    _released = true;
    _atLoopEnd?.cancel();
    _lease.state.removeListener(_follow);
    frames.release();
    _lease
      ..setVolume(_foundVolume)
      ..setLooping(looping: _foundLooping)
      ..release();
  }

  // --- Internals -------------------------------------------------------------

  bool get _isOver => _released || _state.value is VideoSurfaceState$Failed;

  Duration? get _duration => switch (_state.value) {
    VideoSurfaceState$Ready(:final duration) => duration,
    _ => null,
  };

  /// Whether the loop is the whole video, as far as is known yet.
  bool get _isWhole {
    final duration = _duration;
    if (duration == null) return _loop == null;
    return VideoPart(trim: _loop).clampedTo(duration).trim == null;
  }

  // The loop inside the video. Its end is the greatest there is until the
  // video's length is known.
  (Duration, Duration) get _range {
    final duration = _duration;
    final loop = duration == null
        ? _loop
        : VideoPart(trim: _loop).clampedTo(duration).trim;
    return switch (loop) {
      VideoTrim(:final start, :final end) => (start, end),
      null => (Duration.zero, duration ?? _endless),
    };
  }

  static const Duration _endless = Duration(days: 365);

  // Where the playhead turns round: the loop's end, or a little before it
  // where that is the video's own.
  Duration get _turn {
    final (start, end) = _range;
    if (_isWhole || end != _duration) return end;
    final early = end - _endMargin;
    return early > start ? early : end;
  }

  void _enterLoop() {
    final (start, _) = _range;
    final position = _lease.position;
    if (position < start || position >= _turn) _moveTo(start);
  }

  // A player the pool let go for others comes back for it.
  void _moveTo(Duration position) {
    _lease
      ..seekTo(position)
      ..prepare();
  }

  // Takes the player's state: the surface's own is derived from it.
  void _follow() {
    if (_isOver) return;
    final player = _lease.state.value;
    final size = player.displaySize;
    final duration = player.duration;
    final wasOpen = _state.value is VideoSurfaceState$Ready;
    _standingAt.value = effects == null ? null : player.standingAt;
    if (player.phase == PlayerPhase.failed) {
      _atLoopEnd?.cancel();
      _state.value = VideoSurfaceState.failed(_codeOf(player.error));
      return;
    }
    final opens =
        size != null &&
        duration != null &&
        (wasOpen || player.phase == PlayerPhase.ready);
    if (!opens) {
      // Once open it stays open: a player let go, or preparing again, keeps
      // its place and its last known size.
      if (!wasOpen) {
        _state.value = VideoSurfaceState.loading(playing: player.playing);
      }
      return;
    }
    _state.value = VideoSurfaceState.ready(
      size: MediaDimensions(size.width.round(), size.height.round()),
      duration: duration,
      playing: player.playing,
    );
    // The loop asked for while it opened is fitted now that the length is
    // known.
    if (!wasOpen) {
      final whole = _isWhole;
      if (player.looping != whole) _lease.setLooping(looping: whole);
      if (player.playing) _enterLoop();
    }
    if (player.phase == PlayerPhase.ended && player.playing) {
      _moveTo(_range.$1);
    }
    _armLoop();
  }

  // Waits for the end of the loop, while the playhead moves towards it.
  void _armLoop() {
    _atLoopEnd?.cancel();
    _atLoopEnd = null;
    final player = _lease.state.value;
    if (_isOver ||
        _isWhole ||
        !player.playing ||
        player.phase != PlayerPhase.ready) {
      return;
    }
    final left = (_turn - _lease.position) * (1 / player.speed);
    _atLoopEnd = Timer(left > _shortestWait ? left : _shortestWait, () {
      if (_lease.position >= _turn) _moveTo(_range.$1);
      _armLoop();
    });
  }

  static String _codeOf(Object? error) => switch (error) {
    PlayerDecoderBusy() => 'decoderBusy',
    _ => 'unreadable',
  };
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_capture/src/record/record_preview_policy.dart';
import 'package:mpx_core/mpx_core.dart';

/// What a `CaptureRecordSession` plays its preview with: an engine of the
/// host's, under a claim of the [SoundArbiter].
final class RecordPreviewPlayer {
  /// Binds the parts.
  const RecordPreviewPlayer({
    required RecordPreviewEngine engine,
    required SoundArbiter arbiter,
  }) : _engine = engine,
       _arbiter = arbiter;

  final RecordPreviewEngine _engine;
  final SoundArbiter _arbiter;

  /// Opens [take], standing at [at]. [onChange] hears of what happens by
  /// itself.
  @internal
  TakePreview open(
    RecordedTake take, {
    required RecordPreviewPolicy policy,
    required void Function() onChange,
    Duration? at,
  }) => TakePreview._(_engine, _arbiter, policy, onChange, take, at);
}

/// One take in the preview, from its opening to its end.
///
/// It is paused until [play]. A play files a claim, which it keeps while the
/// user pauses, and gives up at the end of the kept part, when the sound is
/// taken for good and with [close].
@internal
final class TakePreview {
  TakePreview._(
    this._engine,
    this._arbiter,
    this._policy,
    this._onChange,
    this._take,
    Duration? at,
  ) {
    _position = _within(at ?? _start);
    _arbiter.addResetListener(_onReset);
    // The picture of a round is there before it is ever played.
    if (_take.kind == RecordKind.round) _open();
  }

  final RecordPreviewEngine _engine;
  final SoundArbiter _arbiter;
  final RecordPreviewPolicy _policy;
  final void Function() _onChange;
  RecordedTake _take;

  RecordPreviewTrack? _track;
  SoundHandle? _handle;
  RecordRefusal? _refusal;
  late Duration _position;
  bool _isPlaying = false;

  /// Whether the arbiter paused it while it played, and may let it go on.
  bool _isInterrupted = false;

  /// What a finger on it found: whether it played, and the kept part.
  ({bool played, RecordTrim? trim})? _held;
  Future<void>? _closing;

  /// Whether what happens now was asked for, and told by who asked.
  bool _isQuiet = false;

  /// The file it plays.
  String get path => _take.path;

  /// How it is heard.
  RecordPlayback get playback => RecordPlayback(
    isPlaying: _isPlaying,
    position: _position,
    refusal: _refusal,
  );

  /// The picture of a round video.
  RecordPicture? get picture => _track?.state.value.picture;

  Duration get _start => _take.trim?.start ?? Duration.zero;
  Duration get _end => _take.trim?.end ?? _take.duration;

  Duration _within(Duration position) => position < _start
      ? _start
      : position > _end
      ? _end
      : position;

  void _tell() {
    if (!_isQuiet && _closing == null) _onChange();
  }

  /// Runs [act], whose changes the caller tells of.
  void _quietly(void Function() act) {
    if (_closing != null) return;
    final before = _isQuiet;
    _isQuiet = true;
    act();
    _isQuiet = before;
  }

  // --- What the user asks ---

  /// Plays from where it is.
  void play() => _quietly(() {
    _held = null;
    if (_isPlaying) return;
    if (_position >= _end - _policy.restartsWithin) _moveTo(_start);
    _begin();
  });

  /// Pauses where it is.
  void pause() => _quietly(() {
    _held = null;
    _halt();
  });

  /// Goes to [position]; not [settled] while a finger moves it.
  void seek(Duration position, {required bool settled}) => _quietly(() {
    final played = _hold();
    _moveTo(_within(position));
    if (settled) _release(plays: played);
  });

  /// The take is [take] now, cut otherwise; not [settled] while a finger holds
  /// a handle.
  void trim(RecordedTake take, {required bool settled}) => _quietly(() {
    if (_held == null && take.trim == _take.trim) return;
    final played = _hold();
    _take = take;
    if (!settled) return _moveTo(_start);
    final before = _held!.trim;
    final isSecond =
        _start == (before?.start ?? Duration.zero) &&
        _end != (before?.end ?? take.duration);
    switch (_policy.release) {
      case RecordTrimRelease.playsOn:
        _moveTo(_start);
        _release(plays: played);
      case RecordTrimRelease.plays:
        _moveTo(isSecond ? _within(_end - _policy.lastMoment) : _start);
        _release(plays: true);
      case RecordTrimRelease.stops:
        _moveTo(_start);
        _release(plays: false);
    }
  });

  /// Holds it still for a finger; whether it played before.
  bool _hold() {
    final held = _held ??= (played: _isPlaying, trim: _take.trim);
    _halt();
    return held.played;
  }

  void _release({required bool plays}) {
    _held = null;
    if (!plays) return;
    _position < _end ? _begin() : _finish();
  }

  // --- The engine ---

  RecordPreviewTrack _open() {
    final track = _track = _engine.open(_take);
    if (_position > Duration.zero) track.seek(_position);
    track.state.addListener(() {
      if (identical(track, _track)) _onTrack(track.state.value);
    });
    return track;
  }

  void _onTrack(RecordPreviewState state) {
    if (_closing != null) return;
    if (state.stand == RecordPreviewStand.failed) return _fail();
    if (_isPlaying) {
      if (state.stand == RecordPreviewStand.ended || state.position >= _end) {
        _finish();
      } else if (_sounds) {
        _position = _within(state.position);
      }
    }
    _tell();
  }

  void _moveTo(Duration position) {
    _position = position;
    _track?.seek(position);
  }

  /// The kept part was heard.
  void _finish() {
    _isPlaying = false;
    _track?.pause();
    _policy.rewindsAtEnd ? _moveTo(_start) : _position = _end;
    _giveUp();
  }

  /// The file cannot be played. The next play tries again.
  void _fail() {
    final track = _track!;
    _track = null;
    if (_isPlaying) {
      _isPlaying = false;
      _refusal = const RecordRefusal.failed();
    }
    final handle = _handle;
    _handle = null;
    unawaited(track.close().whenComplete(() => handle?.dispose()));
    _tell();
  }

  void _onReset() {
    final track = _track;
    if (track == null || _closing != null) return;
    unawaited(track.close());
    _open();
    if (_handle case final handle? when _sounds) _onVerdict(handle.verdict);
    _tell();
  }

  // --- The sound ---

  /// Whether it plays and may be heard.
  bool get _sounds =>
      _isPlaying &&
      switch (_handle?.verdict) {
        SoundVerdict$GoOn() || SoundVerdict$GoOnAtLevel() => true,
        _ => false,
      };

  void _begin() {
    _isPlaying = true;
    _isInterrupted = false;
    _refusal = null;
    if (_handle case final handle? when !handle.isOver) {
      switch (handle.verdict) {
        case SoundVerdict$GoOn(:final fade):
          handle.answer(SoundAnswer.done);
          return _sound(1, fade);
        case SoundVerdict$GoOnAtLevel(:final level, :final fade):
          handle.answer(SoundAnswer.done);
          return _sound(level, fade);
        case SoundVerdict$Pause() ||
            SoundVerdict$Stop() ||
            SoundVerdict$Wait() ||
            SoundVerdict$Refused():
          _giveUp();
      }
    }
    final handle = _handle = _arbiter.file(
      const SoundClaim(SoundKind.recordedPreview),
      onVerdict: _onVerdict,
    );
    _onVerdict(handle.verdict);
  }

  /// Stands still; whoever waits for the sound is told that it is silent.
  void _halt() {
    if (!_isPlaying && !_isInterrupted) return;
    _isPlaying = false;
    _isInterrupted = false;
    _track?.pause();
    _handle?.verdict is SoundVerdict$Wait
        ? _giveUp()
        : _handle?.answer(SoundAnswer.silent);
  }

  void _sound(double level, Duration fade) {
    final track = _track ?? _open();
    // Opening it may have failed at once.
    if (!identical(track, _track)) return;
    track
      ..setVolume(level, fade: fade)
      ..play();
  }

  void _onVerdict(SoundVerdict verdict) {
    // The claim is given up once the player is closed, which is the answer.
    if (_closing != null) return;
    switch (verdict) {
      case SoundVerdict$GoOn(playing: true, :final fade):
        _goOn(1, fade);
      case SoundVerdict$GoOnAtLevel(:final level, :final fade):
        _goOn(level, fade);
      case SoundVerdict$GoOn(playing: false):
        _isInterrupted = false;
      case SoundVerdict$Pause() || SoundVerdict$Stop():
        final played = _isPlaying;
        _isPlaying = false;
        _isInterrupted = played;
        _track?.pause();
        _handle?.answer(played ? SoundAnswer.done : SoundAnswer.silent);
      case SoundVerdict$Refused(:final reason):
        _isPlaying = false;
        _isInterrupted = false;
        _refusal = RecordRefusal.sound(reason);
        _track?.pause();
        _handle = null;
      case SoundVerdict$Wait():
        break;
    }
    _tell();
  }

  void _goOn(double level, Duration fade) {
    if (_isInterrupted) _isPlaying = true;
    _isInterrupted = false;
    _isPlaying ? _sound(level, fade) : _track?.setVolume(level, fade: fade);
  }

  void _giveUp() {
    _isInterrupted = false;
    final handle = _handle;
    _handle = null;
    handle?.dispose();
  }

  /// Ends it. Completes once the player is closed and the claim given up;
  /// until then the claim holds back whoever records next.
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _arbiter.removeResetListener(_onReset);
    _isPlaying = false;
    final track = _track?..pause();
    try {
      await track?.close();
    } finally {
      _giveUp();
    }
  }
}

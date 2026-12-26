import 'dart:async';
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart'
    show FakeSoundArbiter, FakeVideoFrameReader;
import 'package:mpx_player/src/backend/picture_in_picture.dart';
import 'package:mpx_player/src/backend/player_backend.dart';
import 'package:mpx_player/src/frames/player_frame_reader.dart';
import 'package:mpx_player/src/player/player_state.dart';

/// A [PlayerBackend] that plays nothing: its engines move through the phases
/// the way a native one does, and a test drives their playhead.
///
/// With [autoPrepare] an engine becomes ready a microtask after `prepare`, as
/// the contract suite expects; without it the test calls
/// [FakePlayerEngine.completePrepare] or [FakePlayerEngine.fail]. With
/// [autoFirstFrame] a ready engine shows its first frame at once; without it
/// the test calls [FakePlayerEngine.renderFirstFrame], as a native engine
/// shows it a little after it is ready.
final class FakePlayerBackend implements PlayerBackend {
  /// Creates a backend whose media is [videoSize] large and [duration] long.
  /// Keys in [unplayable] fail to prepare.
  FakePlayerBackend({
    this.autoPrepare = true,
    this.videoSize = const Size(1280, 720),
    this.duration = const Duration(seconds: 60),
    this.unplayable = const {},
    this.autoFirstFrame = true,
    this.effects = VideoTone.support,
  });

  /// What the effect chain of its engines draws: nothing really, it is kept in
  /// [FakePlayerEngine.adjust]. [AdjustSupport.none] for a platform without.
  @override
  final AdjustSupport effects;

  /// Whether a ready engine shows its first frame at once.
  final bool autoFirstFrame;

  /// Whether engines become ready on their own.
  final bool autoPrepare;

  /// The picture size every engine reports.
  final Size videoSize;

  /// How long every engine's media lasts.
  final Duration duration;

  /// Whether the platform refuses the next play; used up by it.
  bool refusesNextPlay = false;

  /// Keys whose engines fail to prepare.
  final Set<MediaKey> unplayable;

  @override
  final FakeSoundArbiter arbiter = FakeSoundArbiter();

  @override
  final FakePictureInPicture pictureInPicture = FakePictureInPicture();

  final List<FakePlayerEngine> _created = [];
  int _nextTexture = 1;
  int _nextOutput = 1;

  /// Every engine created, oldest first.
  List<FakePlayerEngine> get created => List.unmodifiable(_created);

  /// The engines not disposed yet.
  List<FakePlayerEngine> get live =>
      _created.where((engine) => !engine.isDisposed).toList();

  /// Every frame reader opened, oldest first.
  final List<FakePlayerFrameReader> frameReaders = [];

  @override
  FakePlayerFrameReader openFrames(MediaKey key) {
    final frames = FakeVideoFrameReader(
      size: MediaDimensions(videoSize.width.round(), videoSize.height.round()),
      duration: duration,
    );
    if (unplayable.contains(key)) {
      frames.failure = const VideoFrameFailed(VideoFrameFailed.unreadable);
    }
    final reader = FakePlayerFrameReader._(key, frames);
    frameReaders.add(reader);
    return reader;
  }

  /// The newest engine created for [key], or null.
  FakePlayerEngine? latestFor(MediaKey key) {
    for (final engine in _created.reversed) {
      if (engine.key == key) return engine;
    }
    return null;
  }

  @override
  FakePlayerEngine create(
    MediaKey key, {
    bool withEffects = false,
    PlayerEngineUse use = const PlayerEngineUse(),
  }) {
    final engine = FakePlayerEngine._(
      this,
      key,
      use: use,
      hasEffects:
          withEffects && use.hasPicture && effects != AdjustSupport.none,
    );
    _created.add(engine);
    return engine;
  }
}

/// A frame reader of [FakePlayerBackend]: the core's [FakeVideoFrameReader]
/// ([frames], which records the requests) with an owner.
final class FakePlayerFrameReader implements PlayerFrameReader {
  FakePlayerFrameReader._(this.key, this.frames);

  /// The media it reads.
  final MediaKey key;

  /// What answers; a test holds or fails its answers.
  final FakeVideoFrameReader frames;

  /// Whether [release] has run.
  bool get isReleased => _released;
  bool _released = false;

  @override
  Future<VideoFrame?> frameAt(
    Duration position, {
    int? maxSide,
    VideoFramePrecision precision = VideoFramePrecision.exact,
    CancellationToken? cancellation,
  }) => frames.frameAt(
    position,
    maxSide: maxSide,
    precision: precision,
    cancellation: cancellation,
  );

  @override
  void release() {
    if (_released) return;
    _released = true;
    frames.release();
  }
}

/// An engine of [FakePlayerBackend].
final class FakePlayerEngine implements SoundTapEngine {
  FakePlayerEngine._(
    this._backend,
    this.key, {
    required this.use,
    required this.hasEffects,
  });

  final FakePlayerBackend _backend;

  /// The media this engine plays.
  final MediaKey key;

  /// What it was made for.
  final PlayerEngineUse use;

  /// Where its sound was sent last.
  SoundOutput get output => _output;
  SoundOutput _output = const SoundOutput.system();

  /// Over which time the volume was last asked for.
  Duration get volumeOver => _volumeOver;
  Duration _volumeOver = Duration.zero;

  /// What taps its sound; null for nothing.
  PlayerSoundTap? get tap => _tap;
  PlayerSoundTap? _tap;

  /// Plays [sound]: whoever taps it hears of it, if it plays.
  void sound(Float32List sound) {
    final tap = _tap;
    if (_disposed || tap == null || !_state.value.playing) return;
    final skipped = sound.length > tap.samples ? sound.length - tap.samples : 0;
    tap.onSound(Float32List.sublistView(sound, skipped));
  }

  /// Whether it was created with an effect chain.
  final bool hasEffects;

  /// What its chain draws; null for untouched frames.
  AdjustPart? get adjust => _adjust;
  AdjustPart? _adjust;

  final ValueNotifier<PlayerState> _state = ValueNotifier(const PlayerState());
  Duration _position = Duration.zero;
  Duration? _pendingSeek;
  bool _disposed = false;
  int _prepares = 0;
  Duration? _preparedFrom;

  /// Whether [dispose] has run.
  bool get isDisposed => _disposed;

  /// How many times [prepare] started a preparation.
  int get prepareCount => _prepares;

  /// Where the last [prepare] started, or null before one.
  Duration? get preparedFrom => _preparedFrom;

  @override
  ValueListenable<PlayerState> get state => _state;

  @override
  int? get soundOutput => _soundOutput;
  int? _soundOutput;

  /// Whether the platform paused it by itself; see [pauseAhead].
  bool get isPausedAhead => _isPausedAhead;
  bool _isPausedAhead = false;

  /// Pauses it as the platform does on a system event it was armed for.
  void pauseAhead() => _isPausedAhead = !_disposed && _state.value.playing;

  @override
  Duration get position => _position;

  @override
  void prepare({Duration startAt = Duration.zero}) {
    if (_disposed || _state.value.phase != PlayerPhase.idle) return;
    _prepares++;
    _preparedFrom = startAt;
    _soundOutput ??= _backend._nextOutput++;
    _position = _clamp(startAt);
    _emit(_state.value.copyWith(phase: PlayerPhase.preparing));
    if (_backend.autoPrepare) scheduleMicrotask(_autoComplete);
  }

  void _autoComplete() {
    if (_disposed || _state.value.phase != PlayerPhase.preparing) return;
    if (_backend.unplayable.contains(key)) {
      fail(StateError('$key cannot play'));
    } else {
      completePrepare();
    }
  }

  /// Ends a preparation successfully: a texture, the size and the duration,
  /// the first buffer, and the first frame unless the backend leaves it to
  /// [renderFirstFrame].
  void completePrepare() {
    if (_disposed || _state.value.phase != PlayerPhase.preparing) return;
    final pending = _pendingSeek;
    _pendingSeek = null;
    if (pending != null) _position = _clamp(pending);
    _emit(
      _state.value.copyWith(
        phase: PlayerPhase.ready,
        textureId: use.hasPicture ? _backend._nextTexture++ : null,
        videoSize: use.hasPicture ? _backend.videoSize : null,
        duration: _backend.duration,
        buffered: [PlayerTimeRange(_position, _clamp(_position + _ahead))],
        firstFrameRendered: use.hasPicture && _backend.autoFirstFrame,
      ),
    );
    _land();
  }

  /// Shows the first frame in the texture of a ready engine.
  void renderFirstFrame() {
    if (_disposed || !use.hasPicture || !_state.value.holdsEngine) return;
    _emit(_state.value.copyWith(firstFrameRendered: true));
    _land();
  }

  static const Duration _ahead = Duration(seconds: 5);

  /// How long a frame shows: the frame readers'.
  static const Duration _frame = Duration(milliseconds: 40);

  // The texture has the frame of the playhead. Only a chain's engine tells.
  void _land() {
    final state = _state.value;
    if (!hasEffects || !state.firstFrameRendered) return;
    final moves = state.playing && state.phase != PlayerPhase.ended;
    final last = _clamp(_backend.duration) - _frame;
    final at = _position > last ? last : _position;
    _emit(
      state.copyWith(
        standingAt: () => moves
            ? null
            : _frame * (at.inMicroseconds ~/ _frame.inMicroseconds),
      ),
    );
  }

  /// Ends a preparation, or playback, with [error].
  void fail(Object error) {
    if (_disposed) return;
    _emit(
      _state.value.released().copyWith(phase: PlayerPhase.failed, error: error),
    );
  }

  /// Reports a stall: the engine waits for bytes.
  void stall() {
    if (_disposed || _state.value.phase != PlayerPhase.ready) return;
    _emit(_state.value.copyWith(phase: PlayerPhase.buffering));
  }

  /// Ends a stall.
  void resume() {
    if (_disposed || _state.value.phase != PlayerPhase.buffering) return;
    _emit(_state.value.copyWith(phase: PlayerPhase.ready));
  }

  /// Moves the playhead as [elapsed] of wall time would, at the current
  /// speed, if the engine plays: wraps when looping, ends otherwise.
  void advance(Duration elapsed) {
    final current = _state.value;
    if (_disposed ||
        _isPausedAhead ||
        !current.playing ||
        current.phase != PlayerPhase.ready) {
      return;
    }
    final duration = current.duration ?? _backend.duration;
    final next = _position + elapsed * current.speed;
    if (next < duration) {
      _position = next;
    } else if (current.looping) {
      _position = Duration(
        microseconds: next.inMicroseconds % duration.inMicroseconds,
      );
    } else {
      _position = duration;
      _emit(current.copyWith(phase: PlayerPhase.ended));
    }
    _land();
  }

  @override
  void play() {
    if (_disposed) return;
    _isPausedAhead = false;
    final isRefused = _backend.refusesNextPlay;
    _backend.refusesNextPlay = false;
    if (isRefused) scheduleMicrotask(_refuse);
    final current = _state.value.copyWith(isRefused: false);
    if (current.phase == PlayerPhase.ended) {
      _position = Duration.zero;
      _emit(current.copyWith(phase: PlayerPhase.ready, playing: true));
      return;
    }
    _emit(current.copyWith(playing: true));
  }

  void _refuse() {
    if (_disposed || !_state.value.playing) return;
    _emit(_state.value.copyWith(playing: false, isRefused: true));
  }

  @override
  void pause() {
    if (_disposed) return;
    _isPausedAhead = false;
    _emit(_state.value.copyWith(playing: false));
    _land();
  }

  @override
  void seekTo(Duration position) {
    if (_disposed) return;
    final phase = _state.value.phase;
    if (phase == PlayerPhase.idle || phase == PlayerPhase.preparing) {
      _pendingSeek = position;
      return;
    }
    _position = _clamp(position);
    if (phase == PlayerPhase.ended && _position < (_state.value.duration!)) {
      _emit(_state.value.copyWith(phase: PlayerPhase.ready));
    }
    if (!_state.value.playing) _land();
  }

  @override
  void setSpeed(double speed) {
    if (_disposed) return;
    _emit(_state.value.copyWith(speed: speed));
  }

  @override
  void setLooping({required bool looping}) {
    if (_disposed) return;
    _emit(_state.value.copyWith(looping: looping));
  }

  @override
  void setVolume(double volume, {Duration over = Duration.zero}) {
    if (_disposed) return;
    _volumeOver = over;
    _emit(
      _state.value.copyWith(volume: volume.clamp(0, use.loudest).toDouble()),
    );
  }

  @override
  void setOutput(SoundOutput output) {
    if (!_disposed) _output = output;
  }

  @override
  void tapSound(PlayerSoundTap? tap) {
    if (!_disposed && use.tapsSound) _tap = tap;
  }

  @override
  void setAdjust(AdjustPart? adjust) {
    if (!_disposed && hasEffects) _adjust = adjust;
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _state.dispose();
  }

  Duration _clamp(Duration position) {
    if (position.isNegative) return Duration.zero;
    final duration = _state.value.duration ?? _backend.duration;
    return position > duration ? duration : position;
  }

  void _emit(PlayerState next) {
    if (_state.value != next) _state.value = next;
  }
}

/// A [PictureInPicture] a test drives: [start] shows the window at once
/// while [supported]; [end] closes it as the user would.
final class FakePictureInPicture implements PictureInPicture {
  final ValueNotifier<PlayerEngine?> _active = ValueNotifier(null);

  /// Whether the fake platform has picture in picture.
  bool supported = true;

  @override
  bool get isSupported => supported;

  @override
  ValueListenable<PlayerEngine?> get active => _active;

  @override
  void start(PlayerEngine engine) {
    if (supported) _active.value = engine;
  }

  @override
  void stop() => _active.value = null;

  /// Closes the window as the user would.
  void end() => _active.value = null;
}

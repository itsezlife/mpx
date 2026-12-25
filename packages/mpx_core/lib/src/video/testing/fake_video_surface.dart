import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_core/src/edit/video_part.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/video/testing/fake_video_effect_chain.dart';
import 'package:mpx_core/src/video/testing/fake_video_frame_reader.dart';
import 'package:mpx_core/src/video/video_surface.dart';

/// A [VideoSurface] with no video: it opens by itself and a test moves its
/// playhead with [advance].
///
/// Without `autoReady` it stays loading until [open] or [fail].
///
/// Its picture has the frame of the playhead at once; with [holdsPicture] it
/// is behind, as a player's is, until [land].
final class FakeVideoSurface implements VideoSurface {
  /// Creates the surface of a video of [size] and [duration]. It draws no
  /// colour changes when [effects] is null.
  FakeVideoSurface({
    this.size = const MediaDimensions(1280, 720),
    this.duration = const Duration(seconds: 60),
    bool autoReady = true,
    this.effects,
    this.picture = const ColoredBox(color: Color(0xFF336699)),
  }) : frames = FakeVideoFrameReader(size: size, duration: duration) {
    if (autoReady) scheduleMicrotask(open);
  }

  /// The size it opens with.
  final MediaDimensions size;

  /// The length it opens with.
  final Duration duration;

  /// What it shows for every frame.
  final Widget picture;

  @override
  final FakeVideoEffectChain? effects;

  @override
  final FakeVideoFrameReader frames;

  /// The key of the widget [buildPicture] gives.
  static const Key pictureKey = ValueKey('FakeVideoSurface.picture');

  final ValueNotifier<VideoSurfaceState> _state = ValueNotifier(
    const VideoSurfaceState.loading(),
  );
  bool _released = false;
  Duration _position = Duration.zero;
  VideoTrim? _loop;

  final ValueNotifier<Duration?> _standingAt = ValueNotifier(null);

  /// Whether a frame waits for [land] to be in the picture.
  bool holdsPicture = false;

  /// Every position asked for with [seekTo], as asked.
  final List<Duration> seeks = [];

  /// The range it loops in, or null for the whole video.
  VideoTrim? get loop => _loop;

  /// Whether the sound is off.
  bool get muted => _muted;
  bool _muted = false;

  @override
  ValueListenable<VideoSurfaceState> get state => _state;

  @override
  Duration get position => _position;

  @override
  ValueListenable<Duration?> get standingAt => _standingAt;

  // --- The test's side -------------------------------------------------------

  /// Ends loading: ready, with what was asked meanwhile applied.
  void open() {
    if (_released || _state.value is! VideoSurfaceState$Loading) return;
    final playing = _state.value.playing;
    _loop = _fitted(_loop);
    _position = _clamped(_position);
    _state.value = VideoSurfaceState.ready(size: size, duration: duration);
    if (!holdsPicture) land();
    if (playing) play();
  }

  /// The picture has the frame of the playhead now: the one it stands on when
  /// paused, one of many while it plays.
  void land() {
    if (_released || _state.value is! VideoSurfaceState$Ready) return;
    _standingAt.value = _state.value.playing ? null : frames.timeAt(_position);
  }

  /// The video cannot play, because of [code].
  void fail([String code = 'unreadable']) {
    if (!_released) _state.value = VideoSurfaceState.failed(code);
  }

  /// Moves a playing playhead as [elapsed] of time would, around the loop.
  void advance(Duration elapsed) {
    if (_released || _state.value is! VideoSurfaceState$Ready) return;
    if (!_state.value.playing) return;
    final (start, end) = _range;
    final into = (_position - start + elapsed).inMicroseconds;
    _position =
        start + Duration(microseconds: into % (end - start).inMicroseconds);
    if (!holdsPicture) land();
  }

  /// Releases the surface, as whoever made it would.
  void release() {
    _released = true;
    effects?.release();
    frames.release();
  }

  // --- VideoSurface ----------------------------------------------------------

  @override
  void play() {
    if (_released) return;
    switch (_state.value) {
      case VideoSurfaceState$Loading():
        _state.value = const VideoSurfaceState.loading(playing: true);
      case VideoSurfaceState$Ready():
        _enterLoop();
        _setPlaying(true);
      case VideoSurfaceState$Failed():
    }
  }

  @override
  void pause() {
    if (_released) return;
    switch (_state.value) {
      case VideoSurfaceState$Loading():
        _state.value = const VideoSurfaceState.loading();
      case VideoSurfaceState$Ready():
        _setPlaying(false);
        if (!holdsPicture) land();
      case VideoSurfaceState$Failed():
    }
  }

  @override
  void seekTo(Duration position) {
    if (_released) return;
    seeks.add(position);
    switch (_state.value) {
      // Kept as asked: the length to clamp it to is not known yet.
      case VideoSurfaceState$Loading():
        _position = position;
      case VideoSurfaceState$Ready(:final playing):
        _position = _clamped(position);
        if (!playing) {
          if (!holdsPicture) land();
          return;
        }
        final (start, end) = _range;
        if (_position < start) _position = start;
        if (_position > end) _position = end;
      case VideoSurfaceState$Failed():
    }
  }

  @override
  void setLoop(VideoTrim? range) {
    if (_released) return;
    switch (_state.value) {
      case VideoSurfaceState$Loading():
        _loop = range;
      case VideoSurfaceState$Ready(:final playing):
        _loop = _fitted(range);
        if (playing) _enterLoop();
      case VideoSurfaceState$Failed():
    }
  }

  @override
  void setMuted({required bool muted}) {
    if (!_released) _muted = muted;
  }

  @override
  Widget buildPicture(BuildContext context) =>
      SizedBox.expand(key: pictureKey, child: picture);

  (Duration, Duration) get _range => switch (_loop) {
    VideoTrim(:final start, :final end) => (start, end),
    null => (Duration.zero, duration),
  };

  void _enterLoop() {
    final (start, end) = _range;
    if (_position < start || _position >= end) _position = start;
  }

  void _setPlaying(bool playing) => _state.value = VideoSurfaceState.ready(
    size: size,
    duration: duration,
    playing: playing,
  );

  Duration _clamped(Duration position) => switch (position) {
    _ when position.isNegative => Duration.zero,
    _ when position > duration => duration,
    _ => position,
  };

  VideoTrim? _fitted(VideoTrim? range) =>
      VideoPart(trim: range).clampedTo(duration).trim;
}

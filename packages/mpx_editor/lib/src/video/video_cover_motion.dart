import 'dart:async';
import 'dart:ui';

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/video/video_edit_controller.dart';
import 'package:mpx_editor/src/video/video_edit_state.dart';

/// How long the parts of a [VideoCoverMotion] take.
@immutable
final class VideoCoverTiming {
  /// Creates the timing; the defaults are the preset look.
  const VideoCoverTiming({
    this.dot = const Duration(milliseconds: 500),
    this.bubble = const Duration(milliseconds: 500),
    this.stay = const Duration(milliseconds: 600),
    this.flight = const Duration(milliseconds: 420),
    this.curve = Curves.easeOutQuint,
    this.flash = 1 / 3,
  });

  /// The dot over the chosen frame, on its way to its held size and back.
  final Duration dot;

  /// The bubble, on its way out of the dot and back into it.
  final Duration bubble;

  /// How long the bubble stays when it is let go of, to be seen.
  final Duration stay;

  /// The picture, on its way into the bubble.
  final Duration flight;

  /// Of all of them.
  final Curve curve;

  /// The share of the [flight] in which the flash over the picture goes; zero
  /// for none.
  final double flash;

  /// This timing with nothing that moves: the bubble is there and gone at once,
  /// and stays in between.
  VideoCoverTiming get withoutMotion => copyWith(
    dot: Duration.zero,
    bubble: Duration.zero,
    flight: Duration.zero,
  );

  /// This timing with the given fields replaced.
  VideoCoverTiming copyWith({
    Duration? dot,
    Duration? bubble,
    Duration? stay,
    Duration? flight,
    Curve? curve,
    double? flash,
  }) => VideoCoverTiming(
    dot: dot ?? this.dot,
    bubble: bubble ?? this.bubble,
    stay: stay ?? this.stay,
    flight: flight ?? this.flight,
    curve: curve ?? this.curve,
    flash: flash ?? this.flash,
  );

  @override
  bool operator ==(Object other) =>
      other is VideoCoverTiming &&
      other.dot == dot &&
      other.bubble == bubble &&
      other.stay == stay &&
      other.flight == flight &&
      other.curve == curve &&
      other.flash == flash;

  @override
  int get hashCode => Object.hash(dot, bubble, stay, flight, curve, flash);
}

/// What shows that the play handle of [VideoEditController] chooses the cover
/// (`VideoEditPolicy.coversByHead`): a dot over the frame, a bubble with its
/// picture that grows out of the dot, and the picture itself, which flies into
/// the bubble when the handle is let go.
///
/// It has no widget: call [advance] on every frame while it [isMoving], and
/// paint [dot], [bubble], [flight] and [frame] when it tells.
///
/// | | handle held | let go | there | its time is over |
/// | --- | --- | --- | --- | --- |
/// | bubble gone | grows | | | |
/// | bubble growing, held | | flight | held | |
/// | flight | goes on, then held | goes on | bubble stays | |
/// | bubble stays | held | | | shrinks |
/// | bubble shrinking | grows from where it is | | gone | |
///
/// Without a picture, or without a place to fly from, a bubble that is let go
/// of stays at once.
final class VideoCoverMotion extends ChangeNotifier {
  /// Creates the motion of the cover [video] has. [flies] tells whether the
  /// picture can be seen, to fly from there. Dispose of it before [video].
  VideoCoverMotion(
    VideoEditController video, {
    required bool Function() flies,
    this.timing = const VideoCoverTiming(),
  }) : _video = video,
       _flies = flies {
    _video.addListener(_follow);
  }

  /// The longest side of the picture that is read.
  static const int _frameSide = 640;

  final VideoEditController _video;
  final bool Function() _flies;

  /// How long everything takes; another one holds from the next way on.
  VideoCoverTiming timing;

  final _Way _dot = _Way();
  final _Way _bubble = _Way();
  final _Way _flight = _Way();
  bool _isHeld = false;
  // The cover that is shown.
  Duration? _cover;
  bool _isFlying = false;
  // How much longer the bubble stays; null while it does not wait to go.
  Duration? _stay;

  // --- What there is to paint -------------------------------------------------

  /// How far the dot is on its way to its held size, 0 to 1.
  double get dot => _dot.value;

  /// How much of the bubble is out of the dot, 0 to 1.
  double get bubble => _bubble.value;

  /// How far the picture is on its way into the bubble; null while it does not
  /// fly.
  double? get flight => _isFlying ? _flight.value : null;

  /// How much of the flash over the picture is there.
  double get flash => switch (flight) {
    final share? when timing.flash > 0 => (1 - share / timing.flash).clamp(
      0,
      1,
    ),
    _ => 0,
  };

  /// The frame of the cover, for the bubble and the flight: the source's,
  /// without the edit. Null until it is read. It stays this object's.
  VideoFrame? get frame => _frame;

  /// Whether time moves something: while true, call [advance] every frame.
  bool get isMoving =>
      _dot.isUnderWay || _bubble.isUnderWay || _isFlying || _stay != null;

  // --- What the user does -----------------------------------------------------

  void _follow() {
    final cover = switch (_video.value.part?.cover) {
      VideoCover$Frame(:final time) => time,
      _ => null,
    };
    final isHeld =
        _video.policy.coversByHead &&
        _video.value.canCover &&
        _video.value.phase == const VideoEditPhase$Dragging(VideoHandle.play);
    if (isHeld) {
      _cover = cover;
      if (cover != null) _ask(cover);
      if (_isHeld) return;
      _isHeld = true;
      _stay = null;
      _dot.go(1, timing.dot);
      if (!_isFlying) _bubble.go(1, timing.bubble);
      _tell();
    } else if (_isHeld) {
      _isHeld = false;
      _letGo();
      _tell();
    } else if (isMoving && cover != _cover) {
      // It was taken back, or is another now: there is nothing to show of it.
      _drop();
      _tell();
    }
  }

  void _letGo() {
    _dot.go(0, timing.dot);
    if (_isFlying) return;
    if (_frame == null || !_flies()) {
      _stay = timing.stay;
      return;
    }
    _bubble.put(0);
    _isFlying = true;
    _flight
      ..put(0)
      ..go(1, timing.flight);
    if (!_flight.isUnderWay) _land();
  }

  void _land() {
    _isFlying = false;
    _bubble.put(1);
    if (!_isHeld) _stay = timing.stay;
  }

  void _drop() {
    _isFlying = false;
    _stay = null;
    _dot.put(0);
    _bubble.put(0);
  }

  /// Lets [elapsed] pass.
  void advance(Duration elapsed) {
    if (!isMoving) return;
    final stay = _stay;
    _dot.advance(elapsed, timing.curve);
    _bubble.advance(elapsed, timing.curve);
    if (_isFlying) {
      _flight.advance(elapsed, timing.curve);
      if (!_flight.isUnderWay) _land();
    } else if (stay != null) {
      _stay = stay > elapsed ? stay - elapsed : null;
      if (_stay == null) _bubble.go(0, timing.bubble);
    }
    _tell();
  }

  void _tell() {
    if (!_isHeld && !isMoving && bubble == 0) _forget();
    notifyListeners();
  }

  // --- The picture ------------------------------------------------------------

  VideoFrame? _frame;
  CancellationToken? _token;
  Duration? _asked;
  Duration? _next;

  // One at a time, and of the places passed meanwhile the last one.
  void _ask(Duration time) {
    if (time == _asked) {
      _next = null;
    } else if (_token != null) {
      _next = time;
    } else {
      _asked = time;
      unawaited(_read(time, _token = CancellationToken()));
    }
  }

  Future<void> _read(Duration time, CancellationToken token) async {
    VideoFrame? frame;
    try {
      frame = await _video.surface.frames.frameAt(
        time,
        maxSide: _frameSide,
        cancellation: token,
      );
    } on VideoFrameFailed {
      // The choice stands without its picture; the one before is not it.
    }
    if (token.isCancelled) return frame?.dispose();
    _token = null;
    if (frame == null) _asked = null;
    final old = _frame;
    _frame = frame;
    notifyListeners();
    old?.dispose();
    if (_next case final next?) {
      _next = null;
      _ask(next);
    }
  }

  void _forget() {
    _token?.cancel();
    _token = null;
    _asked = null;
    _next = null;
    _frame?.dispose();
    _frame = null;
  }

  @override
  void dispose() {
    _video.removeListener(_follow);
    _forget();
    super.dispose();
  }
}

/// A number on its way, from wherever it is.
final class _Way {
  double value = 0;

  double _from = 0;
  double _to = 0;
  Duration _passed = Duration.zero;
  Duration _length = Duration.zero;

  bool get isUnderWay => _passed < _length;

  void put(double value) {
    this.value = _to = value;
    _passed = _length = Duration.zero;
  }

  void go(double to, Duration length) {
    if (to == _to && (isUnderWay || value == to)) return;
    if (length == Duration.zero) return put(to);
    _from = value;
    _to = to;
    _passed = Duration.zero;
    _length = length;
  }

  void advance(Duration elapsed, Curve curve) {
    if (!isUnderWay) return;
    _passed += elapsed;
    value = isUnderWay
        ? lerpDouble(
            _from,
            _to,
            curve.transform(_passed.inMicroseconds / _length.inMicroseconds),
          )!
        : _to;
  }
}

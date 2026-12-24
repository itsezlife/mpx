import 'dart:math' as math;
import 'dart:ui';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/stroke/stroke_dynamics.dart';

/// Takes one pointer's way and gives the [StrokePath] of it.
///
/// Points closer together than [step] are left out: they carry a hand's
/// tremble, not its way. The last one always ends the path all the same, so
/// the stroke reaches the finger, and a stroke that is let go of is the one
/// that was seen.
final class StrokeSampler {
  /// Starts at [start] in source space.
  ///
  /// [step] is in logical pixels, and [scale] says how many of them a source
  /// pixel has now. Without [dynamics] the width is even.
  StrokeSampler({
    required Offset start,
    required this.scale,
    required this.step,
    this.dynamics,
    Duration time = Duration.zero,
    double? pressure,
  }) : _last = start,
       _lastTime = time,
       _tip = start,
       _width = pressure == null || dynamics == null
           ? 1
           : dynamics.atPressure(pressure) {
    _points.add(StrokePoint(start.dx, start.dy, width: _width));
  }

  /// Logical pixels to a source pixel.
  final double scale;

  /// The least way between two points, in logical pixels.
  final double step;

  /// How the width follows the hand; null for an even one.
  final StrokeDynamics? dynamics;

  final List<StrokePoint> _points = [];
  Offset _last;
  Duration _lastTime;
  // Where the pointer is; the last point or less than a step from it.
  Offset _tip;
  double _width;
  bool _isLine = false;

  /// Whether the pointer went further than a tap does.
  bool get hasMoved =>
      _points.length > 1 ||
      _isLine && (_tip - _last).distance * scale >= math.max(step, 1);

  /// How many points there are, the pointer's own place left out.
  int get length => _points.length;

  /// Where a straight line goes on from: the start of the one that is drawn,
  /// or where the pointer is.
  Offset get lineStart => _isLine ? _last : _tip;

  /// Draws a straight line from here to where the pointer is, until it is
  /// told of the hand again with [add]. The line starts where the pointer
  /// was when it began.
  void lineTo(Offset position, {Duration time = Duration.zero}) {
    if (!_isLine) {
      _pin();
      _isLine = true;
    }
    _tip = position;
    _lastTime = time;
  }

  // Makes a corner of where the pointer is: the curve through the points
  // passes a doubled one straight.
  void _pin() {
    if (_tip != _last) _addPoint(_tip);
    if (hasMoved) _addPoint(_tip);
  }

  void _addPoint(Offset position) {
    _points.add(StrokePoint(position.dx, position.dy, width: _width));
    _last = position;
  }

  /// The pointer is at [position], in source space.
  void add(Offset position, {Duration time = Duration.zero, double? pressure}) {
    if (_isLine) {
      _pin();
      _isLine = false;
    }
    _tip = position;
    final way = (position - _last).distance * scale;
    if (way < step || way == 0) return;
    _follow(way, time, pressure);
    if (!hasMoved && pressure == null) {
      // The first width was a guess, and would show as a blob.
      _points[0] = StrokePoint(_last.dx, _last.dy, width: _width);
    }
    _addPoint(position);
    _lastTime = time;
  }

  void _follow(double way, Duration time, double? pressure) {
    final dynamics = this.dynamics;
    if (dynamics == null) return;
    if (pressure != null) {
      _width = dynamics.atPressure(pressure);
      return;
    }
    final elapsed = (time - _lastTime).inMicroseconds / 1000;
    // Two events of one moment say nothing of the speed.
    if (elapsed <= 0) return;
    final wanted = dynamics.atSpeed(way / elapsed);
    final settle = dynamics.settle.inMicroseconds / 1000;
    final most = settle <= 0 || !hasMoved ? double.infinity : elapsed / settle;
    _width += (wanted - _width).clamp(-most, most);
  }

  /// The stroke so far: a dot until the pointer [hasMoved].
  StrokePath get path => StrokePath([
    ..._points,
    if (hasMoved && _tip != _last) StrokePoint(_tip.dx, _tip.dy, width: _width),
  ]);
}

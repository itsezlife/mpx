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

  /// Whether the pointer went further than a tap does.
  bool get hasMoved => _points.length > 1;

  /// The pointer is at [position], in source space.
  void add(Offset position, {Duration time = Duration.zero, double? pressure}) {
    _tip = position;
    final way = (position - _last).distance * scale;
    if (way < step || way == 0) return;
    _follow(way, time, pressure);
    if (!hasMoved && pressure == null) {
      // The first width was a guess, and would show as a blob.
      _points[0] = StrokePoint(_last.dx, _last.dy, width: _width);
    }
    _points.add(StrokePoint(position.dx, position.dy, width: _width));
    _last = position;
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

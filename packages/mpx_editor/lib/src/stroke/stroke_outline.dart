import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:mpx_core/mpx_core.dart';

/// Builds the shape strokes fill: the union of everywhere their round tip
/// was, as one path to be drawn once.
///
/// One path, because a see-through colour drawn in pieces darkens where they
/// meet. A union, because a ribbon closed around the whole stroke cancels
/// itself where it turns back or meets its own cap, and leaves holes there.
/// So the ribbon is cut wherever it would fold over, a round piece fills each
/// cut, and every contour winds the same way: with the non-zero rule, pieces
/// of one winding only ever add up.
///
/// It works in source pixels and never asks for the size it is drawn at, so
/// the same stroke has the same shape in a preview and in an export.
final class StrokeOutlineBuilder {
  final Path _path = Path();

  /// The furthest the shape may stand off the true curve, in source pixels.
  static const double _tolerance = 0.2;

  /// Joints that turn more than this (its cosine) are cut and rounded.
  static const double _smoothTurn = 0.8;

  /// How far the two sides of a cut reach over it, in source pixels.
  static const double _overlap = 1;

  /// Everything added so far.
  Path build() => _path;

  /// Adds the stroke along [stroke], [width] source pixels wide where a
  /// point's own factor is 1. One point is a dot.
  void addStroke(StrokePath stroke, double width) {
    if (stroke.isEmpty) return;
    _addRibbon(_smooth(stroke.points, width / 2));
  }

  /// Adds a straight line with round ends.
  void addLine(Offset from, Offset to, double width) {
    _addRibbon(
      _Samples()
        ..add(from.dx, from.dy, width / 2)
        ..add(to.dx, to.dy, width / 2),
    );
  }

  // --- The curve --------------------------------------------------------------

  // Parabolas through the middles between the points, each bent towards the
  // point: the curve has no corner where the hand made none.
  static _Samples _smooth(List<StrokePoint> points, double radius) {
    final samples = _Samples();
    final first = points.first;
    samples.add(first.x, first.y, first.width * radius);
    if (points.length > 2) {
      var x = (first.x + points[1].x) / 2;
      var y = (first.y + points[1].y) / 2;
      var width = (first.width + points[1].width) / 2;
      samples.add(x, y, width * radius);
      for (var i = 1; i < points.length - 1; i++) {
        final bend = points[i];
        final next = points[i + 1];
        final endX = (bend.x + next.x) / 2;
        final endY = (bend.y + next.y) / 2;
        final endWidth = (bend.width + next.width) / 2;
        final parts = _partsOf(
          bend.x - x,
          bend.y - y,
          endX - bend.x,
          endY - bend.y,
          math.max(width, endWidth) * radius,
        );
        for (var part = 1; part <= parts; part++) {
          final t = part / parts;
          final u = 1 - t;
          samples.add(
            u * u * x + 2 * u * t * bend.x + t * t * endX,
            u * u * y + 2 * u * t * bend.y + t * t * endY,
            (width + (endWidth - width) * t) * radius,
          );
        }
        (x, y, width) = (endX, endY, endWidth);
      }
    }
    if (points.length > 1) {
      final last = points.last;
      samples.add(last.x, last.y, last.width * radius);
    }
    return samples;
  }

  // Into how many straight parts a bend from one leg to the other goes, for
  // its outer edge to keep the tolerance.
  static int _partsOf(double ax, double ay, double bx, double by, double r) {
    final turn = math.atan2(ax * by - ay * bx, ax * bx + ay * by).abs();
    if (turn < 0.01) return 1;
    final leg = math.sqrt(math.max(ax * ax + ay * ay, bx * bx + by * by));
    final outer = r + leg / math.tan(math.min(turn, 3) / 2);
    final step = 2 * math.acos(math.max(0, 1 - _tolerance / outer));
    return (turn / step).ceil().clamp(1, 32);
  }

  // --- The ribbon -------------------------------------------------------------

  void _addRibbon(_Samples at) {
    final last = at.length - 1;
    _addDisc(at.x(0), at.y(0), at.r(0));
    if (last == 0) return;

    // The direction of each segment, and its length.
    final dx = Float64List(last);
    final dy = Float64List(last);
    final length = Float64List(last);
    for (var i = 0; i < last; i++) {
      final x = at.x(i + 1) - at.x(i);
      final y = at.y(i + 1) - at.y(i);
      length[i] = math.sqrt(x * x + y * y);
      dx[i] = x / length[i];
      dy[i] = y / length[i];
    }

    final left = <Offset>[];
    final right = <Offset>[];
    // The line across the stroke at a sample, [past] it along the direction.
    void across(int sample, double dx, double dy, {double past = 0}) {
      final r = at.r(sample);
      final x = at.x(sample) + dx * past;
      final y = at.y(sample) + dy * past;
      left.add(Offset(x + dy * r, y - dx * r));
      right.add(Offset(x - dy * r, y + dx * r));
    }

    void close() {
      _path.addPolygon([...left, ...right.reversed], true);
      left.clear();
      right.clear();
    }

    across(0, dx[0], dy[0]);
    for (var i = 1; i < last; i++) {
      final cos = dx[i - 1] * dx[i] + dy[i - 1] * dy[i];
      // Halfway between the two directions; at a joint it cuts both segments
      // back by the radius times this sine on the inner side.
      final sin = math.sqrt(math.max(0, (1 - cos) / 2));
      final room = math.min(length[i - 1], length[i]) / 2;
      if (cos > _smoothTurn && at.r(i) * sin < room) {
        final x = dx[i - 1] + dx[i];
        final y = dy[i - 1] + dy[i];
        final norm = math.sqrt(x * x + y * y);
        across(i, x / norm, y / norm);
      } else {
        // The pieces reach over the cut: edges that only touch let a hairline
        // of the picture through where they are antialiased.
        final past = math.min(_overlap, at.r(i) / 4);
        across(i, dx[i - 1], dy[i - 1], past: past);
        close();
        _addJoint(at, i, dx, dy, cos);
        across(i, dx[i], dy[i], past: -past);
      }
    }
    across(last, dx[last - 1], dy[last - 1]);
    close();
    _addDisc(at.x(last), at.y(last), at.r(last));
  }

  // Fills the gap a cut leaves on the outer side of a turn.
  void _addJoint(
    _Samples at,
    int i,
    Float64List dx,
    Float64List dy,
    double cos,
  ) {
    final (x, y, r) = (at.x(i), at.y(i), at.r(i));
    // How far the round edge stands above the straight one across the gap.
    final sagitta = r * (1 - math.sqrt(math.max(0, (1 + cos) / 2)));
    if (cos < 0 || sagitta > _tolerance) return _addDisc(x, y, r);
    final clockwise = dx[i - 1] * dy[i] - dy[i - 1] * dx[i] > 0;
    final side = clockwise ? r : -r;
    final from = Offset(x + dy[i - 1] * side, y - dx[i - 1] * side);
    final to = Offset(x + dy[i] * side, y - dx[i] * side);
    _path.addPolygon(
      clockwise ? [Offset(x, y), from, to] : [Offset(x, y), to, from],
      true,
    );
  }

  // An oval winds clockwise on screen, and so does everything above.
  void _addDisc(double x, double y, double r) =>
      _path.addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
}

/// Places along a curve and the radius there, no two on the same spot.
final class _Samples {
  final List<double> _values = [];

  int get length => _values.length ~/ 3;

  double x(int index) => _values[index * 3];
  double y(int index) => _values[index * 3 + 1];
  double r(int index) => _values[index * 3 + 2];

  void add(double x, double y, double r) {
    final last = _values.length - 3;
    if (last >= 0) {
      final (wayX, wayY) = (x - _values[last], y - _values[last + 1]);
      if (wayX * wayX + wayY * wayY < 1e-6) {
        _values[last + 2] = math.max(_values[last + 2], r);
        return;
      }
    }
    _values.addAll([x, y, r]);
  }
}

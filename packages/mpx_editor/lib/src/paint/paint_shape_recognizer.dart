import 'dart:math' as math;
import 'dart:ui';

import 'package:mpx_editor/src/paint/paint_tool.dart';

/// Says which shape a drawn line was meant to be.
///
/// The line is taken at evenly spaced points, brought to one size, and held
/// against drawings of each shape; the mean distance between the two says how
/// alike they are. A box, an ellipse and a bubble are looked for upright, a
/// star and an arrow at any turn.
abstract final class PaintShapeRecognizer {
  /// How many points of a line are compared.
  static const int _count = 48;

  /// The least likeness, 0 to 1, that is taken for a shape.
  static const double _leastScore = 0.86;

  /// A line that is less high than this part of its width, or the other way
  /// round, is a line.
  static const double _leastAspect = 0.12;

  /// How far apart the ends of a closed shape may be, as a part of the way.
  static const double _widestGap = 0.18;

  /// How far off upright a box may be drawn, and in what steps it is tried.
  static const double _uprightReach = 12 * math.pi / 180;
  static const int _uprightSteps = 3;

  /// How far off the turn of its first point a star or an arrow is tried.
  static const double _freeReach = 25 * math.pi / 180;
  static const double _precision = 2 * math.pi / 180;

  static final List<_Template> _templates = _buildTemplates();

  /// The shape of the line through [points], in their space, whose upright is
  /// the viewer's; null for a line that is none.
  static RecognizedShape? recognize(List<Offset> points) {
    final line = _resample(points);
    if (line == null) return null;
    final bounds = _boundsOf(line);
    if (bounds.shortestSide < bounds.longestSide * _leastAspect / 2) {
      return null;
    }
    var length = 0.0;
    for (var i = 1; i < line.length; i++) {
      length += (line[i] - line[i - 1]).distance;
    }
    final isClosed = (line.last - line.first).distance < length * _widestGap;

    final upright = [
      if (isClosed)
        for (var step = -_uprightSteps; step <= _uprightSteps; step++)
          ?_even(_turned(line, _uprightReach * step / _uprightSteps)),
    ];

    _Template? best;
    var bestScore = _leastScore;
    for (final template in _templates) {
      if (template.isClosed != isClosed) continue;
      final score = template.isUpright
          ? template.uprightScoreOf(upright)
          : template.freeScoreOf(line);
      if (score <= bestScore) continue;
      bestScore = score;
      best = template;
    }
    return switch (best?.kind) {
      null => null,
      PaintShapeKind.arrow => _arrow(line),
      PaintShapeKind.star => _star(line),
      PaintShapeKind.bubble => _bubble(line, bounds),
      final kind => RecognizedShape(kind, box: bounds),
    };
  }

  // --- What the shape is like -------------------------------------------------

  static RecognizedShape _arrow(List<Offset> line) {
    final tail = line.first;
    var tip = 0;
    for (final (index, point) in line.indexed) {
      if ((point - tail).distance > (line[tip] - tail).distance) tip = index;
    }
    var head = 0.0;
    for (final point in line.skip(tip + 1)) {
      head = math.max(head, (point - line[tip]).distance);
    }
    return RecognizedShape(
      PaintShapeKind.arrow,
      box: Rect.fromPoints(tail, line[tip]),
      tail: tail,
      tip: line[tip],
      headLength: head,
    );
  }

  static RecognizedShape _star(List<Offset> line) {
    final center = _middleOf(line);
    var top = 0.0;
    var farthest = 0.0;
    for (final point in line) {
      final way = point - center;
      if (way.distance <= farthest) continue;
      farthest = way.distance;
      top = way.direction;
    }
    // Its points were not drawn equally long: their mean.
    const fifth = 2 * math.pi / 5;
    final reaches = List<double>.filled(5, 0);
    for (final point in line) {
      final way = point - center;
      final index = ((way.direction - top) / fifth).round() % 5;
      reaches[index] = math.max(reaches[index], way.distance);
    }
    final radius = reaches.reduce((a, b) => a + b) / 5;
    final turn = (top + math.pi / 2) % fifth;
    return RecognizedShape(
      PaintShapeKind.star,
      box: Rect.fromCircle(center: center, radius: radius),
      angle: turn > fifth / 2 ? turn - fifth : turn,
    );
  }

  static RecognizedShape _bubble(List<Offset> line, Rect bounds) {
    final tail = line.reduce((a, b) => a.dy > b.dy ? a : b);
    // The body ends where the line is lowest away from the tail.
    var bottom = bounds.top + bounds.height / 2;
    for (final point in line) {
      if ((point.dx - tail.dx).abs() > bounds.width * 0.3) {
        bottom = math.max(bottom, point.dy);
      }
    }
    return RecognizedShape(
      PaintShapeKind.bubble,
      box: Rect.fromLTRB(bounds.left, bounds.top, bounds.right, bottom),
      tail: tail,
    );
  }

  // --- The drawings -----------------------------------------------------------

  static List<_Template> _buildTemplates() {
    final templates = <_Template>[];
    void add(
      PaintShapeKind kind,
      List<Offset> corners, {
      required bool isClosed,
      bool isUpright = false,
      int starts = 1,
    }) {
      final way = isClosed ? [...corners, corners.first] : corners;
      for (final line in [
        _resample(way)!,
        if (isClosed) _resample(way.reversed.toList())!,
      ]) {
        for (var start = 0; start < starts; start++) {
          // The last point is the first one again.
          final ring = line.length - 1;
          final from = start * ring ~/ starts;
          templates.add(
            _Template(
              kind,
              starts == 1
                  ? line
                  : [for (var i = 0; i <= ring; i++) line[(from + i) % ring]],
              isClosed: isClosed,
              isUpright: isUpright,
            ),
          );
        }
      }
    }

    Offset round(double turns, {bool isInner = false}) => Offset.fromDirection(
      turns * 2 * math.pi - math.pi / 2,
      isInner ? 0.4316 : 1,
    );

    const starts = 16;
    add(
      PaintShapeKind.ellipse,
      [for (var i = 0; i < 48; i++) round(i / 48)],
      isClosed: true,
      isUpright: true,
      starts: starts,
    );
    add(
      PaintShapeKind.rectangle,
      const [Offset.zero, Offset(1, 0), Offset(1, 1), Offset(0, 1)],
      isClosed: true,
      isUpright: true,
      starts: starts,
    );
    for (final (left, tip, right) in const [
      (0.55, 0.85, 0.8),
      (0.2, 0.15, 0.45),
      (0.4, 0.5, 0.6),
    ]) {
      add(
        PaintShapeKind.bubble,
        [
          Offset.zero,
          const Offset(1, 0),
          const Offset(1, 0.72),
          Offset(right, 0.72),
          Offset(tip, 1),
          Offset(left, 0.72),
          const Offset(0, 0.72),
        ],
        isClosed: true,
        isUpright: true,
        starts: starts,
      );
      // A round body, open where the tail is.
      const away = 0.07;
      final at = math.atan2(0.36, tip - 0.5);
      add(
        PaintShapeKind.bubble,
        [
          Offset(tip, 1),
          for (var i = 0; i <= 32; i++)
            const Offset(0.5, 0.37) +
                Offset.fromDirection(
                  at + 2 * math.pi * (away + (1 - 2 * away) * i / 32),
                ).scale(0.5, 0.37),
        ],
        isClosed: true,
        isUpright: true,
        starts: starts,
      );
    }
    add(PaintShapeKind.star, [
      for (var i = 0; i < 5; i++) round(i * 2 / 5),
    ], isClosed: true);
    for (final first in const [0, 1]) {
      add(PaintShapeKind.star, [
        for (var i = first; i < first + 10; i++)
          round(i / 10, isInner: i.isOdd),
      ], isClosed: true);
    }
    for (final side in const [1.0, -1.0]) {
      for (final head in const [0.2, 0.35, 0.5]) {
        final left = Offset(1 - head * 0.8, head * 0.7 * side);
        final right = Offset(left.dx, -left.dy);
        const tip = Offset(1, 0);
        add(PaintShapeKind.arrow, [
          Offset.zero,
          tip,
          left,
          tip,
          right,
        ], isClosed: false);
        add(PaintShapeKind.arrow, [
          Offset.zero,
          tip,
          left,
          right,
        ], isClosed: false);
      }
    }
    return templates;
  }

  // --- Lines ------------------------------------------------------------------

  // [points] at even spaces along their way; null for a dot.
  static List<Offset>? _resample(List<Offset> points) {
    var length = 0.0;
    for (var i = 1; i < points.length; i++) {
      length += (points[i] - points[i - 1]).distance;
    }
    if (length <= 0) return null;
    final step = length / (_count - 1);
    final result = [points.first];
    var left = step;
    var from = points.first;
    for (final to in points.skip(1)) {
      var way = (to - from).distance;
      while (way >= left && result.length < _count - 1) {
        from = Offset.lerp(from, to, left / way)!;
        result.add(from);
        way = (to - from).distance;
        left = step;
      }
      left -= way;
      from = to;
    }
    while (result.length < _count) {
      result.add(points.last);
    }
    return result;
  }

  static Rect _boundsOf(List<Offset> line) {
    var bounds = line.first & Size.zero;
    for (final point in line) {
      bounds = bounds.expandToInclude(point & Size.zero);
    }
    return bounds;
  }

  static Offset _middleOf(List<Offset> line) =>
      line.reduce((a, b) => a + b) / line.length.toDouble();

  static List<Offset> _turned(List<Offset> line, double angle) {
    final (cos, sin) = (math.cos(angle), math.sin(angle));
    return [
      for (final Offset(:dx, :dy) in line)
        Offset(dx * cos - dy * sin, dx * sin + dy * cos),
    ];
  }

  // [line] squared, its points at even spaces after that: a flat box has them
  // where a square one has.
  static List<Offset>? _even(List<Offset> line) {
    final squared = _squared(line);
    return squared == null ? null : _squared(_resample(squared)!);
  }

  // [line] one wide and one high about its middle; null when it is flat.
  static List<Offset>? _squared(List<Offset> line) {
    final bounds = _boundsOf(line);
    if (bounds.shortestSide < bounds.longestSide * _leastAspect) return null;
    final scaled = [
      for (final point in line)
        Offset(point.dx / bounds.width, point.dy / bounds.height),
    ];
    final middle = _middleOf(scaled);
    return [for (final point in scaled) point - middle];
  }
}

/// What a line was meant to be, in the space of its points.
final class RecognizedShape {
  /// Creates the finding.
  const RecognizedShape(
    this.kind, {
    required this.box,
    this.angle = 0,
    this.tail,
    this.tip,
    this.headLength,
  });

  /// Which shape it is.
  final PaintShapeKind kind;

  /// The body, before its turn.
  final Rect box;

  /// Its turn in radians.
  final double angle;

  /// Where a bubble points, or an arrow starts.
  final Offset? tail;

  /// Where an arrow points.
  final Offset? tip;

  /// The length of an arrow's head.
  final double? headLength;
}

/// One way to draw a shape.
final class _Template {
  _Template(
    this.kind,
    List<Offset> line, {
    required this.isClosed,
    required this.isUpright,
  }) : _line = PaintShapeRecognizer._squared(
         isUpright ? PaintShapeRecognizer._even(line)! : _straight(line),
       )!;

  final PaintShapeKind kind;
  final bool isClosed;
  final bool isUpright;
  final List<Offset> _line;

  // Turned so that the first point is right of the middle: at any turn a line
  // is brought to the same one.
  static List<Offset> _straight(List<Offset> line) {
    final way = line.first - PaintShapeRecognizer._middleOf(line);
    return PaintShapeRecognizer._turned(line, -way.direction);
  }

  /// How alike the best of [lines] is, 0 to 1: one line at some turns.
  double uprightScoreOf(List<List<Offset>> lines) {
    var nearest = double.infinity;
    for (final line in lines) {
      nearest = math.min(nearest, _distanceTo(line));
    }
    return 1 - nearest / math.sqrt1_2;
  }

  /// How alike [line] is, 0 to 1, at the turn that fits best.
  double freeScoreOf(List<Offset> line) {
    final from = _straight(line);
    const reach = PaintShapeRecognizer._freeReach;
    // The distance has one lowest place in the reach: a golden section.
    const golden = 0.618034;
    var (low, high) = (-reach, reach);
    var first = golden * low + (1 - golden) * high;
    var second = (1 - golden) * low + golden * high;
    var atFirst = _distance(from, first);
    var atSecond = _distance(from, second);
    while (high - low > PaintShapeRecognizer._precision) {
      if (atFirst < atSecond) {
        high = second;
        (second, atSecond) = (first, atFirst);
        first = golden * low + (1 - golden) * high;
        atFirst = _distance(from, first);
      } else {
        low = first;
        (first, atFirst) = (second, atSecond);
        second = (1 - golden) * low + golden * high;
        atSecond = _distance(from, second);
      }
    }
    return 1 - math.min(atFirst, atSecond) / math.sqrt1_2;
  }

  double _distance(List<Offset> line, double angle) {
    final turned = PaintShapeRecognizer._squared(
      PaintShapeRecognizer._turned(line, angle),
    );
    return turned == null ? double.infinity : _distanceTo(turned);
  }

  double _distanceTo(List<Offset> line) {
    var sum = 0.0;
    for (var i = 0; i < line.length; i++) {
      sum += (line[i] - _line[i]).distance;
    }
    return sum / line.length;
  }
}

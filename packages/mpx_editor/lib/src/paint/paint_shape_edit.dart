import 'dart:math' as math;
import 'dart:ui';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/paint/paint_tool.dart';

/// The geometry of a shape in hand: where its handles are, and what holding
/// one makes of it. All in source space, all from the shape as it was when
/// the gesture began, so no rounding adds up along the way.
abstract final class PaintShapeEdit {
  /// A rounding of a box's corners, as a part of half its shorter side.
  static const double _rounding = 0.234;

  /// The length of an arrow's head as a part of the arrow's, and as a number
  /// of line widths, whichever is longer.
  static const double _headOfLength = 0.16;
  static const double _headOfThickness = 2.5;

  /// The angle between an arrow's head and its line.
  static const double headAngle = math.pi / 6;

  static const Set<PaintHandle> _corners = {
    PaintHandle.topLeft,
    PaintHandle.topRight,
    PaintHandle.bottomLeft,
    PaintHandle.bottomRight,
  };

  /// A new shape about [center], as large as [radii] says (from the middle to
  /// a side, across and down), upright for someone who sees the picture turned
  /// by [angle].
  static PaintShape create(
    PaintShapeKind kind, {
    required Offset center,
    required Size radii,
    required EditAngle angle,
    required EditColor color,
    required double thickness,
    required bool filled,
  }) {
    final box = ShapeBox(
      center: _point(center),
      radiusX: radii.width,
      radiusY: radii.height,
      angle: angle,
    );
    final rounding = radii.shortestSide * _rounding;
    PaintShape figure(FigureKind kind, {double rounding = 0}) =>
        PaintShape$Figure(
          kind: kind,
          box: box,
          color: color,
          thickness: thickness,
          filled: filled,
          rounding: rounding,
        );
    switch (kind) {
      case PaintShapeKind.rectangle:
        return figure(FigureKind.rectangle, rounding: rounding);
      case PaintShapeKind.ellipse:
        return figure(FigureKind.ellipse);
      case PaintShapeKind.star:
        return figure(FigureKind.star);
      case PaintShapeKind.bubble:
        return PaintShape$Bubble(
          box: box,
          tail: _point(
            center +
                _turn(
                  Offset(radii.width * 0.8, radii.height * 1.2 + thickness),
                  angle.radians,
                ),
          ),
          rounding: rounding,
          color: color,
          thickness: thickness,
          filled: filled,
        );
      case PaintShapeKind.arrow:
        final half = _turn(Offset(0, radii.height), angle.radians);
        return createArrow(
          tail: center + half,
          tip: center - half,
          color: color,
          thickness: thickness,
        );
    }
  }

  /// A new arrow, its head as long as fits it when [headLength] is not given.
  static PaintShape createArrow({
    required Offset tail,
    required Offset tip,
    required EditColor color,
    required double thickness,
    double? headLength,
  }) {
    final length = (tip - tail).distance;
    return PaintShape$Arrow(
      tail: _point(tail),
      tip: _point(tip),
      headLength: _head(
        headLength ??
            math.max(length * _headOfLength, thickness * _headOfThickness),
        length,
      ),
      color: color,
      thickness: thickness,
    );
  }

  /// A new shape drawn from one corner of its box to the other; an arrow
  /// points from the first to the second.
  static PaintShape createBetween(
    PaintShapeKind kind, {
    required Offset from,
    required Offset to,
    required EditAngle angle,
    required EditColor color,
    required double thickness,
    required bool filled,
  }) {
    if (kind == PaintShapeKind.arrow) {
      return createArrow(
        tail: from,
        tip: to,
        color: color,
        thickness: thickness,
      );
    }
    final diagonal = _turn(to - from, -angle.radians);
    return create(
      kind,
      center: (from + to) / 2,
      radii: Size(diagonal.dx.abs() / 2, diagonal.dy.abs() / 2),
      angle: angle,
      color: color,
      thickness: thickness,
      filled: filled,
    );
  }

  /// [shape] with another line, colour or inside; an arrow has no inside.
  static PaintShape restyle(
    PaintShape shape, {
    EditColor? color,
    double? thickness,
    bool? filled,
  }) => switch (shape) {
    PaintShape$Figure() => _figure(
      shape,
      color: color,
      thickness: thickness,
      filled: filled,
    ),
    PaintShape$Bubble() => _bubble(
      shape,
      color: color,
      thickness: thickness,
      filled: filled,
    ),
    PaintShape$Arrow() => _arrow(shape, color: color, thickness: thickness),
  };

  // --- Handles ----------------------------------------------------------------

  /// Where [shape] can be held.
  static Map<PaintHandle, Offset> handles(PaintShape shape) => switch (shape) {
    PaintShape$Figure(kind: FigureKind.star, :final box) => {
      PaintHandle.point:
          _offset(box.center) +
          Offset.fromDirection(
            box.angle.radians + _starPoint,
            math.min(box.radiusX, box.radiusY),
          ),
    },
    PaintShape$Figure(:final box) => _boxHandles(box),
    PaintShape$Bubble(:final box, :final tail) => {
      ..._boxHandles(box),
      PaintHandle.tail: _offset(tail),
    },
    PaintShape$Arrow() => {
      PaintHandle.tail: _offset(shape.tail),
      PaintHandle.tip: _offset(shape.tip),
      PaintHandle.middle: _offset(shape.middle),
      PaintHandle.head: headEnds(shape).$1,
    },
  };

  static Map<PaintHandle, Offset> _boxHandles(ShapeBox box) => {
    for (final corner in _corners)
      corner:
          _offset(box.center) +
          _turn(
            _cornerOf(corner).scale(box.radiusX, box.radiusY),
            box.angle.radians,
          ),
    PaintHandle.turn:
        _offset(box.center) + _turn(Offset(0, -box.radiusY), box.angle.radians),
  };

  /// [shape] with [handle] brought to [to]. With [keepsShape] a corner keeps
  /// the proportions of its box and is as near to [to] as that lets it.
  static PaintShape drag(
    PaintShape shape,
    PaintHandle handle,
    Offset to, {
    bool keepsShape = false,
  }) {
    switch (shape) {
      case PaintShape$Figure(:final box):
        if (handle == PaintHandle.point) {
          final way = to - _offset(box.center);
          if (way == Offset.zero) return shape;
          return _figure(
            shape,
            box: box.copyWith(
              radiusX: way.distance,
              radiusY: way.distance,
              angle: EditAngle.radians(way.direction - _starPoint),
            ),
          );
        }
        final next = _dragBox(box, handle, to, keepsShape: keepsShape);
        return _figure(
          shape,
          box: next,
          rounding: _roundingFor(shape.rounding, box, next),
        );
      case PaintShape$Bubble(:final box):
        if (handle == PaintHandle.tail) {
          return _bubble(shape, tail: _outside(box, to));
        }
        final next = _dragBox(box, handle, to, keepsShape: keepsShape);
        return _bubble(
          shape,
          box: next,
          rounding: _roundingFor(shape.rounding, box, next),
          tail: _outside(next, _offset(shape.tail)),
        );
      case PaintShape$Arrow():
        return _dragArrow(shape, handle, to);
    }
  }

  static ShapeBox _dragBox(
    ShapeBox box,
    PaintHandle handle,
    Offset to, {
    required bool keepsShape,
  }) {
    final center = _offset(box.center);
    final angle = box.angle.radians;
    if (handle == PaintHandle.turn) {
      final way = to - center;
      if (way == Offset.zero) return box;
      return box.copyWith(
        angle: EditAngle.radians(way.direction + math.pi / 2),
      );
    }
    if (!_corners.contains(handle)) return box;
    final opposite =
        center -
        _turn(_cornerOf(handle).scale(box.radiusX, box.radiusY), angle);
    var diagonal = _turn(to - opposite, -angle);
    if (keepsShape) {
      final whole = _cornerOf(handle).scale(2 * box.radiusX, 2 * box.radiusY);
      final share =
          (diagonal.dx * whole.dx + diagonal.dy * whole.dy) /
          whole.distanceSquared;
      // Neither side gets thinner than a side can be.
      final least = 2 / math.min(whole.dx.abs(), whole.dy.abs());
      diagonal = whole * (share.abs() < least ? least : share);
    }
    // Pulled over the opposite corner, the box goes on from its other side.
    final radiusX = math.max(1, diagonal.dx.abs() / 2);
    final radiusY = math.max(1, diagonal.dy.abs() / 2);
    final half = Offset(
      diagonal.dx < 0 ? -radiusX.toDouble() : radiusX.toDouble(),
      diagonal.dy < 0 ? -radiusY.toDouble() : radiusY.toDouble(),
    );
    return box.copyWith(
      center: _point(opposite + _turn(half, angle)),
      radiusX: radiusX.toDouble(),
      radiusY: radiusY.toDouble(),
    );
  }

  static PaintShape _dragArrow(
    PaintShape$Arrow arrow,
    PaintHandle handle,
    Offset to,
  ) {
    switch (handle) {
      case PaintHandle.tail:
        return _arrow(arrow, tail: to);
      case PaintHandle.tip:
        return _arrow(arrow, tip: to);
      case PaintHandle.middle:
        final tail = _offset(arrow.tail);
        final way = _offset(arrow.tip) - tail;
        if (way.distanceSquared == 0) return arrow;
        final from = to - (tail + way / 2);
        return _arrow(
          arrow,
          bend: (from.dy * way.dx - from.dx * way.dy) / way.distanceSquared,
        );
      case PaintHandle.head:
        final tip = _offset(arrow.tip);
        final along = _turn(_directionAtTip(arrow), headAngle);
        final back = tip - to;
        return _arrow(
          arrow,
          headLength: _head(
            math.max(
              back.dx * along.dx + back.dy * along.dy,
              arrow.thickness * 2,
            ),
            (tip - _offset(arrow.tail)).distance,
          ),
        );
      case _:
        return arrow;
    }
  }

  // --- The whole shape --------------------------------------------------------

  /// [shape] moved [by].
  static PaintShape move(PaintShape shape, Offset by) =>
      _map(shape, (point) => point + by, scale: 1, turn: 0);

  /// [shape] turned by [radians] about its own middle; [withTail] says whether
  /// a bubble's tail goes along. An arrow stays.
  static PaintShape turn(
    PaintShape shape,
    double radians, {
    required bool withTail,
  }) {
    ShapeBox turned(ShapeBox box) =>
        box.copyWith(angle: EditAngle.radians(box.angle.radians + radians));
    switch (shape) {
      case PaintShape$Figure(:final box):
        return _figure(shape, box: turned(box));
      case PaintShape$Bubble(:final box, :final tail):
        final center = _offset(box.center);
        return _bubble(
          shape,
          box: turned(box),
          tail: withTail
              ? center + _turn(_offset(tail) - center, radians)
              : null,
        );
      case PaintShape$Arrow():
        return shape;
    }
  }

  /// The box of [shape]; null for an arrow.
  static ShapeBox? boxOf(PaintShape shape) => switch (shape) {
    PaintShape$Figure(:final box) || PaintShape$Bubble(:final box) => box,
    PaintShape$Arrow() => null,
  };

  /// The outermost points of [shape], for a rectangle around it; without its
  /// line and a bubble's tail.
  static List<Offset> corners(PaintShape shape) => switch (boxOf(shape)) {
    final box? => [
      for (final corner in _corners)
        _offset(box.center) +
            _turn(
              _cornerOf(corner).scale(box.radiusX, box.radiusY),
              box.angle.radians,
            ),
    ],
    null => [
      for (final MapEntry(key: handle, value: place) in handles(shape).entries)
        if (handle != PaintHandle.head) place,
    ],
  };

  /// [shape] moved, turned and scaled as two fingers on it went, from the
  /// places in [from] to the ones in [to]. The line keeps its width.
  static PaintShape pinch(
    PaintShape shape, {
    required (Offset, Offset) from,
    required (Offset, Offset) to,
  }) {
    final before = from.$2 - from.$1;
    final after = to.$2 - to.$1;
    // Fingers on one spot have no span to compare with.
    if (before.distance < 1 || after.distance < 1) return shape;
    final scale = after.distance / before.distance;
    final turn = after.direction - before.direction;
    final old = (from.$1 + from.$2) / 2;
    final now = (to.$1 + to.$2) / 2;
    return _map(
      shape,
      (point) => now + _turn(point - old, turn) * scale,
      scale: scale,
      turn: turn,
    );
  }

  static PaintShape _map(
    PaintShape shape,
    Offset Function(Offset point) at, {
    required double scale,
    required double turn,
  }) {
    ShapeBox box(ShapeBox box) => ShapeBox(
      center: _point(at(_offset(box.center))),
      radiusX: box.radiusX * scale,
      radiusY: box.radiusY * scale,
      angle: EditAngle.radians(box.angle.radians + turn),
    );
    return switch (shape) {
      PaintShape$Figure() => _figure(
        shape,
        box: box(shape.box),
        rounding: shape.rounding * scale,
      ),
      PaintShape$Bubble() => _bubble(
        shape,
        box: box(shape.box),
        tail: at(_offset(shape.tail)),
        rounding: shape.rounding * scale,
      ),
      PaintShape$Arrow() => _arrow(
        shape,
        tail: at(_offset(shape.tail)),
        tip: at(_offset(shape.tip)),
        headLength: shape.headLength * scale,
      ),
    };
  }

  /// How far [point] is from [shape]: 0 inside its box, filled or not, so
  /// that an outline can be held too.
  static double distance(PaintShape shape, Offset point) => switch (shape) {
    PaintShape$Figure(:final box, :final thickness) => _boxDistance(
      box,
      thickness,
      point,
    ),
    PaintShape$Bubble(:final box, :final thickness, :final tail) => math.min(
      _boxDistance(box, thickness, point),
      math.max(
        0,
        _lineDistance(_offset(box.center), _offset(tail), point) -
            thickness / 2,
      ),
    ),
    PaintShape$Arrow(:final thickness) => () {
      var nearest = double.infinity;
      var from = _offset(shape.tail);
      final control = bendControl(shape);
      final tip = _offset(shape.tip);
      for (var part = 1; part <= 12; part++) {
        final t = part / 12;
        final to =
            _offset(shape.tail) * ((1 - t) * (1 - t)) +
            control * (2 * t * (1 - t)) +
            tip * (t * t);
        nearest = math.min(nearest, _lineDistance(from, to, point));
        from = to;
      }
      return math.max<double>(0, nearest - thickness / 2);
    }(),
  };

  static double _boxDistance(ShapeBox box, double thickness, Offset point) {
    final at = _turn(point - _offset(box.center), -box.angle.radians);
    return Offset(
      math.max(0, at.dx.abs() - box.radiusX - thickness / 2),
      math.max(0, at.dy.abs() - box.radiusY - thickness / 2),
    ).distance;
  }

  static double _lineDistance(Offset from, Offset to, Offset point) {
    final way = to - from;
    final square = way.distanceSquared;
    if (square == 0) return (point - from).distance;
    final at = point - from;
    final along = ((at.dx * way.dx + at.dy * way.dy) / square).clamp(0.0, 1.0);
    return (at - way * along).distance;
  }

  // --- Arrows -----------------------------------------------------------------

  /// The point the parabola of [arrow]'s line bends towards.
  static Offset bendControl(PaintShape$Arrow arrow) =>
      _offset(arrow.middle) * 2 -
      (_offset(arrow.tail) + _offset(arrow.tip)) / 2;

  /// The two back ends of [arrow]'s head.
  static (Offset, Offset) headEnds(PaintShape$Arrow arrow) {
    final tip = _offset(arrow.tip);
    final direction = _directionAtTip(arrow) * arrow.headLength;
    return (
      tip - _turn(direction, headAngle),
      tip - _turn(direction, -headAngle),
    );
  }

  static Offset _directionAtTip(PaintShape$Arrow arrow) {
    final way = _offset(arrow.tip) - bendControl(arrow);
    return way.distance == 0 ? const Offset(0, -1) : way / way.distance;
  }

  // A head longer than a third of its arrow leaves no line to see.
  static double _head(double wanted, double length) =>
      math.min(wanted, length / 3);

  // --- Parts ------------------------------------------------------------------

  /// Where a star's handle is before its turn: its second point, clockwise
  /// from the top.
  static const double _starPoint = -math.pi / 2 + 2 * math.pi / 5;

  static double _roundingFor(double rounding, ShapeBox from, ShapeBox to) =>
      rounding *
      math.min(to.radiusX, to.radiusY) /
      math.min(from.radiusX, from.radiusY);

  // A tail inside its bubble is no tail: it goes to the nearest edge.
  static Offset _outside(ShapeBox box, Offset tail) {
    final center = _offset(box.center);
    final at = _turn(tail - center, -box.angle.radians);
    final overX = box.radiusX - at.dx.abs();
    final overY = box.radiusY - at.dy.abs();
    if (overX <= 0 || overY <= 0) return tail;
    return center +
        _turn(
          overX < overY
              ? Offset(at.dx < 0 ? -box.radiusX : box.radiusX, at.dy)
              : Offset(at.dx, at.dy < 0 ? -box.radiusY : box.radiusY),
          box.angle.radians,
        );
  }

  static Offset _cornerOf(PaintHandle corner) => switch (corner) {
    PaintHandle.topLeft => const Offset(-1, -1),
    PaintHandle.topRight => const Offset(1, -1),
    PaintHandle.bottomLeft => const Offset(-1, 1),
    _ => const Offset(1, 1),
  };

  static PaintShape$Figure _figure(
    PaintShape$Figure shape, {
    ShapeBox? box,
    EditColor? color,
    double? thickness,
    bool? filled,
    double? rounding,
  }) => PaintShape$Figure(
    kind: shape.kind,
    box: box ?? shape.box,
    color: color ?? shape.color,
    thickness: thickness ?? shape.thickness,
    filled: filled ?? shape.filled,
    rounding: rounding ?? shape.rounding,
  );

  static PaintShape$Bubble _bubble(
    PaintShape$Bubble shape, {
    ShapeBox? box,
    Offset? tail,
    EditColor? color,
    double? thickness,
    bool? filled,
    double? rounding,
  }) => PaintShape$Bubble(
    box: box ?? shape.box,
    tail: tail == null ? shape.tail : _point(tail),
    rounding: rounding ?? shape.rounding,
    color: color ?? shape.color,
    thickness: thickness ?? shape.thickness,
    filled: filled ?? shape.filled,
  );

  static PaintShape$Arrow _arrow(
    PaintShape$Arrow shape, {
    Offset? tail,
    Offset? tip,
    double? bend,
    double? headLength,
    EditColor? color,
    double? thickness,
  }) => PaintShape$Arrow(
    tail: tail == null ? shape.tail : _point(tail),
    tip: tip == null ? shape.tip : _point(tip),
    bend: bend ?? shape.bend,
    headLength: headLength ?? shape.headLength,
    color: color ?? shape.color,
    thickness: thickness ?? shape.thickness,
  );

  static Offset _offset(SourcePoint point) => Offset(point.x, point.y);

  static SourcePoint _point(Offset offset) => SourcePoint(offset.dx, offset.dy);

  static Offset _turn(Offset offset, double radians) {
    final cos = math.cos(radians);
    final sin = math.sin(radians);
    return Offset(
      offset.dx * cos - offset.dy * sin,
      offset.dx * sin + offset.dy * cos,
    );
  }
}

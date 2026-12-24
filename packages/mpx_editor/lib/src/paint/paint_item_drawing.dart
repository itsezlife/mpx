import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/paint/paint_shape_edit.dart';
import 'package:mpx_editor/src/stroke/stroke.dart';

/// One painted item, ready to be drawn as often as needed: its outline is
/// worked out once.
///
/// It draws in source space, and the size of the canvas changes nothing in
/// what it draws.
sealed class PaintItemDrawing {
  /// Works out the drawing of [item].
  factory PaintItemDrawing(PaintItem item) {
    final color = Color(item.color.argb);
    return switch (item) {
      PaintItem$Stroke(:final brush) => switch (brush) {
        PaintBrush.pen => _Filled(color, _outline(item, 1)),
        PaintBrush.marker => _Filled(
          color.withValues(alpha: color.a * _markerOpacity),
          _outline(item, _markerWidth),
        ),
        PaintBrush.arrow => _Filled(color, _arrowOutline(item)),
        PaintBrush.neon => _Neon(
          color,
          glow: _outline(item, _neonWidth),
          core: _outline(item, _neonCore),
          sigma: item.size * _neonBlur,
        ),
        PaintBrush.eraser => _Erased(_outline(item, 1)),
        PaintBrush.blur => throw UnsupportedError('Not drawn: ${brush.name}'),
      },
      PaintShape() => _Shape(color, item),
    };
  }

  PaintItemDrawing._(Color color) : _color = color;

  // A brush's own width, as a factor of the stroke's size.
  static const double _markerWidth = 1.5;
  static const double _neonWidth = 1.45;
  static const double _neonCore = 0.45;

  static const double _markerOpacity = 0.4;
  static const double _neonBlur = 0.35;

  // An arrow brush's head, in stroke sizes and radians.
  static const double _headLength = 3;
  static const double _headAngle = 0.45;

  // How much of the stroke's end, in sizes, says where its arrow points. One
  // shorter than this has no direction yet, and no head: a tap is a dot.
  static const double _headBase = 1.5;

  /// Whether [item] can be drawn. The blur brush needs the picture below, and
  /// is not drawn yet.
  static bool canDraw(PaintItem item) =>
      item is! PaintItem$Stroke || item.brush != PaintBrush.blur;

  /// Whether [item] takes paint away, so that it must be drawn on a layer
  /// that holds the paint and nothing else.
  static bool erases(PaintItem item) =>
      item is PaintItem$Stroke && item.brush == PaintBrush.eraser;

  final Color _color;

  /// Draws the item.
  void paint(Canvas canvas);

  static Path _outline(PaintItem$Stroke stroke, double factor) =>
      (StrokeOutlineBuilder()..addStroke(stroke.path, stroke.size * factor))
          .build();

  static Path _arrowOutline(PaintItem$Stroke stroke) {
    final builder = StrokeOutlineBuilder()..addStroke(stroke.path, stroke.size);
    final points = stroke.path.points;
    final tip = Offset(points.last.x, points.last.y);
    for (final point in points.reversed) {
      final way = tip - Offset(point.x, point.y);
      if (way.distance < stroke.size * _headBase) continue;
      for (final angle in const [_headAngle, -_headAngle]) {
        final end = Offset.fromDirection(
          way.direction + math.pi + angle,
          stroke.size * _headLength,
        );
        builder.addLine(tip, tip + end, stroke.size * points.last.width);
      }
      break;
    }
    return builder.build();
  }
}

/// An outline in one colour. Drawn in one go, so a see-through stroke does
/// not darken where it crosses itself.
final class _Filled extends PaintItemDrawing {
  _Filled(super.color, this._path) : super._();

  final Path _path;

  @override
  void paint(Canvas canvas) => canvas.drawPath(_path, Paint()..color = _color);
}

/// A glow around a white core.
final class _Neon extends PaintItemDrawing {
  _Neon(
    super.color, {
    required Path glow,
    required Path core,
    required double sigma,
  }) : _glow = glow,
       _core = core,
       _sigma = sigma,
       super._();

  final Path _glow;
  final Path _core;
  final double _sigma;

  @override
  void paint(Canvas canvas) => canvas
    ..drawPath(
      _glow,
      Paint()
        ..color = _color
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, _sigma),
    )
    ..drawPath(
      _core,
      Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: _color.a),
    );
}

/// Clears what is under it on the layer.
final class _Erased extends PaintItemDrawing {
  _Erased(this._path) : super._(const Color(0xFF000000));

  final Path _path;

  @override
  void paint(Canvas canvas) =>
      canvas.drawPath(_path, Paint()..blendMode = BlendMode.clear);
}

/// A shape: a line around it, and its inside when it is filled.
final class _Shape extends PaintItemDrawing {
  _Shape(super.color, PaintShape shape)
    : _thickness = shape.thickness,
      super._() {
    switch (shape) {
      case PaintShape$Figure(:final box, :final filled):
        final rect = Rect.fromLTRB(
          -box.radiusX,
          -box.radiusY,
          box.radiusX,
          box.radiusY,
        );
        final path = switch (shape.kind) {
          FigureKind.rectangle =>
            Path()..addRRect(_rounded(rect, shape.rounding)),
          FigureKind.ellipse => Path()..addOval(rect),
          FigureKind.star => _star(math.min(box.radiusX, box.radiusY)),
        };
        _line = path.transform(_placed(box));
        if (filled) _inside = _line;
      case PaintShape$Bubble(:final box, :final tail, :final filled):
        final body =
            (Path()..addRRect(
                  _rounded(
                    Rect.fromLTRB(
                      -box.radiusX,
                      -box.radiusY,
                      box.radiusX,
                      box.radiusY,
                    ),
                    shape.rounding,
                  ),
                ))
                .transform(_placed(box));
        _line = Path.combine(PathOperation.union, body, _tail(box, tail));
        if (filled) _inside = _line;
      case PaintShape$Arrow(:final tail, :final tip):
        final control = PaintShapeEdit.bendControl(shape);
        final (left, right) = PaintShapeEdit.headEnds(shape);
        final head = Path()
          ..moveTo(tip.x, tip.y)
          ..lineTo(left.dx, left.dy)
          ..lineTo(right.dx, right.dy)
          ..close();
        _line = Path()
          ..moveTo(tail.x, tail.y)
          ..quadraticBezierTo(control.dx, control.dy, tip.x, tip.y)
          ..addPath(head, Offset.zero);
        _inside = head;
    }
  }

  final double _thickness;
  late final Path _line;
  Path? _inside;

  // The outer and the inner radius of a regular star.
  static const double _starInner = 0.4316;

  static RRect _rounded(Rect rect, double rounding) => RRect.fromRectAndRadius(
    rect,
    Radius.circular(math.min(rounding, rect.shortestSide / 2)),
  );

  static Path _star(double radius) => Path()
    ..addPolygon([
      for (var i = 0; i < 10; i++)
        Offset.fromDirection(
          -math.pi / 2 + i * math.pi / 5,
          i.isEven ? radius : radius * _starInner,
        ),
    ], true);

  // From the middle of the bubble, a quarter as wide as it there.
  static Path _tail(ShapeBox box, SourcePoint tail) {
    final center = Offset(box.center.x, box.center.y);
    final tip = Offset(tail.x, tail.y);
    final way = tip - center;
    if (way == Offset.zero) return Path();
    final side = Offset.fromDirection(
      way.direction + math.pi / 2,
      math.min(box.radiusX, box.radiusY) / 2,
    );
    return Path()..addPolygon([center + side, tip, center - side], true);
  }

  static Float64List _placed(ShapeBox box) {
    final cos = math.cos(box.angle.radians);
    final sin = math.sin(box.angle.radians);
    return Float64List(16)
      ..[0] = cos
      ..[1] = sin
      ..[4] = -sin
      ..[5] = cos
      ..[10] = 1
      ..[12] = box.center.x
      ..[13] = box.center.y
      ..[15] = 1;
  }

  @override
  void paint(Canvas canvas) {
    final inside = _inside;
    // The line lies half over the inside: see-through, both are drawn solid
    // on a layer of their own, and the layer is what is seen through.
    final isLayered = inside != null && _thickness > 0 && _color.a < 1;
    final color = isLayered ? _color.withValues(alpha: 1) : _color;
    if (isLayered) {
      canvas.saveLayer(
        _line.getBounds().inflate(_thickness),
        Paint()..color = _color,
      );
    }
    if (inside != null) canvas.drawPath(inside, Paint()..color = color);
    if (_thickness > 0) {
      canvas.drawPath(
        _line,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = _thickness
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
    if (isLayered) canvas.restore();
  }
}

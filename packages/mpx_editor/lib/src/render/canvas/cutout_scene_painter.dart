import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mpx_editor/src/cutout/cutout.dart';

/// Paints what the cutout shows over the picture: the objects that can be
/// tapped, lit in what is dimmed, the rest as it goes, and how large the brush
/// is while that is chosen.
///
/// Put it over the canvas, under an `IgnorePointer`.
class CutoutScenePainter extends CustomPainter {
  /// Paints the scene of [cutout].
  CutoutScenePainter(
    this.cutout, {
    required this.background,
    this.tokens = const CutoutSceneTokens(),
    this.isStill = false,
  }) : super(
         repaint: Listenable.merge([cutout, cutout.scene, cutout.brushMark]),
       );

  /// The engine.
  final CutoutController cutout;

  /// What is behind the picture: what goes ends in it.
  final Color background;

  /// The look.
  final CutoutSceneTokens tokens;

  /// Whether nothing moves along the contours, for a user who asked for less
  /// motion.
  final bool isStill;

  @override
  void paint(Canvas canvas, Size size) {
    if (cutout.scene.value case final scene?) _paintScene(canvas, scene);
    if (cutout.value.isSizing) {
      _paintBrush(canvas, size);
    } else if (cutout.brushMark.value case final mark?) {
      _paintMark(canvas, mark);
    }
  }

  void _paintScene(Canvas canvas, CutoutScene scene) {
    final CutoutScene(:picture, :subjects, :picked, :dissolve) = scene;
    final shown = picked == null ? subjects : [picked];
    // Everything beside them. A zoomed picture may be larger than the canvas.
    final rest = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(picture);
    var lit = Path();
    for (final subject in shown) {
      lit = Path.combine(PathOperation.union, lit, subject);
    }
    rest.addPath(lit, Offset.zero);
    canvas
      ..save()
      ..clipRect(picture)
      ..drawPath(
        rest,
        Paint()
          ..color = Color.lerp(
            tokens.dim,
            background.withValues(alpha: 1),
            dissolve,
          )!,
      );
    if (dissolve < 1) {
      final colour = tokens.contour.withValues(
        alpha: tokens.contour.a * (1 - dissolve),
      );
      for (final subject in shown) {
        _paintContour(canvas, subject, scene.elapsed, colour);
      }
    }
    canvas.restore();
  }

  void _paintContour(
    Canvas canvas,
    Path contour,
    Duration elapsed,
    Color colour,
  ) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = tokens.contourWidth
      ..strokeJoin = StrokeJoin.round;
    final bounds = contour.getBounds();
    if (bounds.isEmpty) return;
    final turns = isStill
        ? 0.0
        : elapsed.inMicroseconds / tokens.period.inMicroseconds;
    // A light that goes around: one colour, stronger where it is.
    final light = SweepGradient(
      colors: [
        colour,
        colour.withValues(alpha: colour.a * tokens.shade),
        colour,
        colour.withValues(alpha: colour.a * tokens.shade),
        colour,
      ],
      transform: GradientRotation(turns * 2 * math.pi),
    ).createShader(bounds);
    canvas
      ..drawPath(
        contour,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = tokens.contourWidth + tokens.glow
          ..strokeJoin = StrokeJoin.round
          ..shader = light
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, tokens.glow / 2),
      )
      ..drawPath(contour, line..shader = light);
  }

  // Seen on a light picture by its shade.
  void _paintMark(Canvas canvas, Rect mark) {
    final line = Paint()..style = PaintingStyle.stroke;
    canvas
      ..drawOval(
        mark,
        line
          ..strokeWidth = 2.5
          ..color = tokens.dim,
      )
      ..drawOval(
        mark,
        line
          ..strokeWidth = 1
          ..color = tokens.contour,
      );
  }

  void _paintBrush(Canvas canvas, Size size) {
    final width = cutout.brushWidth;
    if (width == null) return;
    final center = cutout.canvasCenter ?? size.center(Offset.zero);
    canvas
      ..drawCircle(center, width / 2, Paint()..color = tokens.brush)
      ..drawCircle(
        center,
        width / 2,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = tokens.contour,
      );
  }

  @override
  bool shouldRepaint(CutoutScenePainter oldDelegate) =>
      oldDelegate.cutout != cutout ||
      oldDelegate.background != background ||
      oldDelegate.tokens != tokens ||
      oldDelegate.isStill != isStill;
}

/// The look of a [CutoutScenePainter].
@immutable
final class CutoutSceneTokens {
  /// Creates tokens; the defaults are the preset look.
  const CutoutSceneTokens({
    this.dim = const Color(0x99000000),
    this.contour = const Color(0xFFFFFFFF),
    this.contourWidth = 2,
    this.glow = 8,
    this.shade = 0.25,
    this.period = const Duration(seconds: 3),
    this.brush = const Color(0x66FFFFFF),
  });

  /// Over everything that cannot be tapped.
  final Color dim;

  /// The contours of what can, the edge of the brush, and the ring that shows
  /// it under a mouse.
  final Color contour;

  /// How wide a contour is.
  final double contourWidth;

  /// How far it glows.
  final double glow;

  /// How strong a contour is between the lights that go around it, 0 to 1.
  final double shade;

  /// How long a light takes to go around once.
  final Duration period;

  /// The brush, while its size is chosen.
  final Color brush;

  /// These tokens with the given fields replaced.
  CutoutSceneTokens copyWith({
    Color? dim,
    Color? contour,
    double? contourWidth,
    double? glow,
    double? shade,
    Duration? period,
    Color? brush,
  }) => CutoutSceneTokens(
    dim: dim ?? this.dim,
    contour: contour ?? this.contour,
    contourWidth: contourWidth ?? this.contourWidth,
    glow: glow ?? this.glow,
    shade: shade ?? this.shade,
    period: period ?? this.period,
    brush: brush ?? this.brush,
  );

  @override
  bool operator ==(Object other) =>
      other is CutoutSceneTokens &&
      other.dim == dim &&
      other.contour == contour &&
      other.contourWidth == contourWidth &&
      other.glow == glow &&
      other.shade == shade &&
      other.period == period &&
      other.brush == brush;

  @override
  int get hashCode =>
      Object.hash(dim, contour, contourWidth, glow, shade, period, brush);
}

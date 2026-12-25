import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/adjust/adjust.dart';

/// The look of what the colour tools draw over the picture.
@immutable
final class AdjustSceneTokens {
  /// Creates tokens; the defaults are the preset look.
  const AdjustSceneTokens({
    this.region = const Color(0xFFFFFFFF),
    this.bandWidth = 1.5,
    this.circleWidth = 2,
    this.center = 8,
    this.grid = const Color(0x99FFFFFF),
    this.gridWidth = 1,
    this.straightWidth = 2,
    this.curveWidth = 2,
    this.curves = const {
      CurveChannel.all: Color(0xFFFFFFFF),
      CurveChannel.red: Color(0xFFED3D4C),
      CurveChannel.green: Color(0xFF10EE9D),
      CurveChannel.blue: Color(0xFF3377FB),
    },
    this.number = const TextStyle(fontSize: 13, color: Color(0xFFBFBFBF)),
    this.numberBottom = 4,
  });

  /// The lines around what the blur leaves sharp, and its middle.
  final Color region;

  /// How thick the lines of a band are.
  final double bandWidth;

  /// How thick the circles are.
  final double circleWidth;

  /// The radius of the middle.
  final double center;

  /// The lines between the five tones, and the curve that changes nothing.
  final Color grid;

  /// How thick the lines between the tones are.
  final double gridWidth;

  /// How thick the curve that changes nothing is.
  final double straightWidth;

  /// How thick the open curve is.
  final double curveWidth;

  /// The colour of the open curve.
  final Map<CurveChannel, Color> curves;

  /// The number of each tone.
  final TextStyle number;

  /// From the line the numbers stand on to the end of the picture.
  final double numberBottom;

  /// These tokens with the given fields replaced.
  AdjustSceneTokens copyWith({
    Color? region,
    double? bandWidth,
    double? circleWidth,
    double? center,
    Color? grid,
    double? gridWidth,
    double? straightWidth,
    double? curveWidth,
    Map<CurveChannel, Color>? curves,
    TextStyle? number,
    double? numberBottom,
  }) => AdjustSceneTokens(
    region: region ?? this.region,
    bandWidth: bandWidth ?? this.bandWidth,
    circleWidth: circleWidth ?? this.circleWidth,
    center: center ?? this.center,
    grid: grid ?? this.grid,
    gridWidth: gridWidth ?? this.gridWidth,
    straightWidth: straightWidth ?? this.straightWidth,
    curveWidth: curveWidth ?? this.curveWidth,
    curves: curves ?? this.curves,
    number: number ?? this.number,
    numberBottom: numberBottom ?? this.numberBottom,
  );

  @override
  bool operator ==(Object other) =>
      other is AdjustSceneTokens &&
      other.region == region &&
      other.bandWidth == bandWidth &&
      other.circleWidth == circleWidth &&
      other.center == center &&
      other.grid == grid &&
      other.gridWidth == gridWidth &&
      other.straightWidth == straightWidth &&
      other.curveWidth == curveWidth &&
      mapEquals(other.curves, curves) &&
      other.number == number &&
      other.numberBottom == numberBottom;

  @override
  int get hashCode => Object.hash(
    region,
    bandWidth,
    circleWidth,
    center,
    grid,
    gridWidth,
    straightWidth,
    curveWidth,
    Object.hashAll([
      for (final channel in CurveChannel.values) curves[channel],
    ]),
    number,
    numberBottom,
  );
}

/// Draws the scene of the colour tools: the region a blur leaves sharp, or the
/// open curve with its tones. It draws no picture.
final class AdjustScenePainter extends CustomPainter {
  /// Draws the scene of [tool]; the numbers are written in [textStyle] with
  /// the tokens' over it.
  AdjustScenePainter(
    this.tool, {
    required this.textStyle,
    this.tokens = const AdjustSceneTokens(),
  }) : super(repaint: tool.scene);

  /// The colour tools on the picture.
  final AdjustCanvas tool;

  /// The style of the text around.
  final TextStyle textStyle;

  /// The look.
  final AdjustSceneTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    switch (tool.scene.value) {
      case null:
        break;
      case final AdjustScene$Blur scene:
        _paintBlur(canvas, size, scene);
      case final AdjustScene$Curves scene:
        _paintCurves(canvas, scene);
    }
    canvas.restore();
  }

  // --- The blur ---------------------------------------------------------------

  void _paintBlur(Canvas canvas, Size size, AdjustScene$Blur scene) {
    final AdjustScene$Blur(:shape, :center, :across, :inner, :outer) = scene;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..color = tokens.region;
    switch (shape) {
      case RegionalBlurShape.radial:
        paint.strokeWidth = tokens.circleWidth;
        canvas
          ..drawPath(_ring(center, inner, marks: 22, gap: 6.15), paint)
          ..drawPath(_ring(center, outer, marks: 64, gap: 2.02), paint);
      case RegionalBlurShape.linear:
        paint.strokeWidth = tokens.bandWidth;
        // From the middle to beyond the farthest corner.
        final reach =
            center.distance +
            (size.bottomRight(Offset.zero) - center).distance +
            size.longestSide;
        final along = Offset(-across.dy, across.dx);
        final lines = Path();
        for (final side in const [-1.0, 1.0]) {
          _dash(lines, center + across * (inner * side), along, reach, 12);
          _dash(lines, center + across * (outer * side), along, reach, 6);
        }
        canvas.drawPath(lines, paint);
    }
    canvas.drawCircle(center, tokens.center, Paint()..color = tokens.region);
  }

  static Path _ring(
    Offset center,
    double radius, {
    required int marks,
    required double gap,
  }) {
    final place = Rect.fromCircle(center: center, radius: radius);
    final step = 2 * math.pi / marks;
    final length = step - gap * math.pi / 180;
    final path = Path();
    for (var i = 0; i < marks; i++) {
      path.addArc(place, i * step, length);
    }
    return path;
  }

  static void _dash(
    Path path,
    Offset middle,
    Offset along,
    double reach,
    double length,
  ) {
    const gap = 6.0;
    final step = length + gap;
    final count = (reach / step).ceil();
    for (var i = -count; i < count; i++) {
      final from = middle + along * (i * step);
      final to = from + along * length;
      path
        ..moveTo(from.dx, from.dy)
        ..lineTo(to.dx, to.dy);
    }
  }

  // --- The curves -------------------------------------------------------------

  void _paintCurves(Canvas canvas, AdjustScene$Curves scene) {
    final AdjustScene$Curves(:area, :curves, :channel) = scene;
    final fifth = area.width / ToneLevel.values.length;
    final grid = Path();
    for (var i = 1; i < ToneLevel.values.length; i++) {
      grid
        ..moveTo(area.left + fifth * i, area.top)
        ..lineTo(area.left + fifth * i, area.bottom);
    }
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..color = tokens.grid
      ..strokeWidth = tokens.gridWidth;
    canvas
      ..drawPath(grid, line)
      ..drawLine(
        area.bottomLeft,
        area.topRight,
        line..strokeWidth = tokens.straightWidth,
      );

    for (final (i, level) in ToneLevel.values.indexed) {
      _paintNumber(
        canvas,
        curves.of(channel).of(level).toStringAsFixed(2),
        Rect.fromLTWH(area.left + fifth * i, area.top, fifth, area.height),
      );
    }

    // Curves nobody touched change nothing. For the others it is the line of
    // the table that is applied, at a distance that hides its 8-bit steps.
    final table = curves.isIdentity ? null : ToneCurveTable.of(curves);
    const steps = 64;
    final path = Path();
    for (var i = 0; i <= steps; i++) {
      final x = i / steps;
      final y = table?.valueOf(channel, x) ?? x;
      final point = Offset(
        area.left + area.width * x,
        area.bottom - area.height * y,
      );
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = tokens.curveWidth
        ..strokeJoin = StrokeJoin.round
        ..color = tokens.curves[channel] ?? tokens.region,
    );
  }

  // In the middle of its tone, smaller where the picture is too narrow.
  void _paintNumber(Canvas canvas, String text, Rect tone) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: textStyle.merge(tokens.number)),
      textDirection: TextDirection.ltr,
    )..layout();
    final scale = math.min(1, tone.width * 0.9 / painter.width).toDouble();
    final baseline = painter.computeDistanceToActualBaseline(
      TextBaseline.alphabetic,
    );
    canvas
      ..save()
      ..translate(tone.center.dx, tone.bottom - tokens.numberBottom)
      ..scale(scale);
    painter.paint(canvas, Offset(-painter.width / 2, -baseline));
    canvas.restore();
    painter.dispose();
  }

  @override
  bool shouldRepaint(AdjustScenePainter oldDelegate) =>
      oldDelegate.tool != tool ||
      oldDelegate.textStyle != textStyle ||
      oldDelegate.tokens != tokens;
}

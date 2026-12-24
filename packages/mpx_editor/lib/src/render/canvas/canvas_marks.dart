import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:mpx_editor/src/paint/paint.dart';

/// The look of what is drawn over the picture around the selected entity or
/// shape: the frame, the handles, the lines that show what holds it.
@immutable
final class CanvasMarkTokens {
  /// Creates tokens; the defaults are the preset look.
  const CanvasMarkTokens({
    this.line = const Color(0xFFFFFFFF),
    this.shadow = const Color(0x50000000),
    this.frameWidth = 2,
    this.frameDash = 10,
    this.frameGap = 10,
    this.frameCap = StrokeCap.round,
    this.frameRounds = true,
    this.frameRadius = 12,
    this.framesTyping = true,
    this.grip = const Color(0xFF1A9CFF),
    this.gripRadius = 5.66,
    this.gripEdge = 2.66,
    this.handle = const Color(0xFF007AFF),
    this.turnHandle = const Color(0xFF2CD058),
    this.handleRadius = 5,
    this.handleEdge = 1,
    this.axisWidth = 0.8,
    this.axisDash = 8,
    this.guideWidth = 2,
    this.brushWidth = 1,
    this.comes = const Duration(milliseconds: 280),
    this.yields = const Duration(milliseconds: 250),
    this.curve = const Cubic(0.23, 1, 0.32, 1),
    this.scaleFrom = 0.9,
  });

  /// The look in a window: a thin frame that is there at once.
  static const CanvasMarkTokens $Desktop = CanvasMarkTokens(
    frameWidth: 1,
    frameDash: 4,
    frameGap: 2,
    frameCap: StrokeCap.butt,
    frameRounds: false,
    frameRadius: 0,
    framesTyping: false,
    grip: Color(0xFF3CCAEF),
    gripRadius: 5,
    gripEdge: 1,
    handle: Color(0xFF3CCAEF),
    comes: Duration.zero,
    yields: Duration.zero,
    scaleFrom: 1,
  );

  /// The frame, the edges of the handles, the guides.
  final Color line;

  /// The soft edge of [line], for a light picture.
  final Color shadow;

  /// The width of an entity's frame.
  final double frameWidth;

  /// The length of a dash of the frame.
  final double frameDash;

  /// Between two dashes.
  final double frameGap;

  /// The ends of a dash.
  final StrokeCap frameCap;

  /// Whether the frame of a sticker or an emoji is round; else it is a
  /// rectangle as any other.
  final bool frameRounds;

  /// The radius of the frame's corners.
  final double frameRadius;

  /// Whether a text has its frame while it is typed.
  final bool framesTyping;

  /// The two handles of an entity.
  final Color grip;

  /// How large they are, to the middle of their edge.
  final double gripRadius;

  /// How thick their edge is.
  final double gripEdge;

  /// A handle of a shape.
  final Color handle;

  /// The handle that turns a shape.
  final Color turnHandle;

  /// How large a shape's handle is.
  final double handleRadius;

  /// How thick its edge is.
  final double handleEdge;

  /// The width of the line along an arrow, through its handles.
  final double axisWidth;

  /// The length of a dash of that line, and of a gap.
  final double axisDash;

  /// The width of the lines that show what holds the entity or the shape.
  final double guideWidth;

  /// The width of the ring that shows the brush under a mouse.
  final double brushWidth;

  /// How long the frame takes to come and to go.
  final Duration comes;

  /// How long it takes to make room for two fingers, and to be back.
  final Duration yields;

  /// The curve of both.
  final Curve curve;

  /// How large the frame is as it comes and as it goes.
  final double scaleFrom;

  /// These tokens with the given fields replaced.
  CanvasMarkTokens copyWith({
    Color? line,
    Color? shadow,
    double? frameWidth,
    double? frameDash,
    double? frameGap,
    StrokeCap? frameCap,
    bool? frameRounds,
    double? frameRadius,
    bool? framesTyping,
    Color? grip,
    double? gripRadius,
    double? gripEdge,
    Color? handle,
    Color? turnHandle,
    double? handleRadius,
    double? handleEdge,
    double? axisWidth,
    double? axisDash,
    double? guideWidth,
    double? brushWidth,
    Duration? comes,
    Duration? yields,
    Curve? curve,
    double? scaleFrom,
  }) => CanvasMarkTokens(
    line: line ?? this.line,
    shadow: shadow ?? this.shadow,
    frameWidth: frameWidth ?? this.frameWidth,
    frameDash: frameDash ?? this.frameDash,
    frameGap: frameGap ?? this.frameGap,
    frameCap: frameCap ?? this.frameCap,
    frameRounds: frameRounds ?? this.frameRounds,
    frameRadius: frameRadius ?? this.frameRadius,
    framesTyping: framesTyping ?? this.framesTyping,
    grip: grip ?? this.grip,
    gripRadius: gripRadius ?? this.gripRadius,
    gripEdge: gripEdge ?? this.gripEdge,
    handle: handle ?? this.handle,
    turnHandle: turnHandle ?? this.turnHandle,
    handleRadius: handleRadius ?? this.handleRadius,
    handleEdge: handleEdge ?? this.handleEdge,
    axisWidth: axisWidth ?? this.axisWidth,
    axisDash: axisDash ?? this.axisDash,
    guideWidth: guideWidth ?? this.guideWidth,
    brushWidth: brushWidth ?? this.brushWidth,
    comes: comes ?? this.comes,
    yields: yields ?? this.yields,
    curve: curve ?? this.curve,
    scaleFrom: scaleFrom ?? this.scaleFrom,
  );

  @override
  bool operator ==(Object other) =>
      other is CanvasMarkTokens &&
      other.line == line &&
      other.shadow == shadow &&
      other.frameWidth == frameWidth &&
      other.frameDash == frameDash &&
      other.frameGap == frameGap &&
      other.frameCap == frameCap &&
      other.frameRounds == frameRounds &&
      other.frameRadius == frameRadius &&
      other.framesTyping == framesTyping &&
      other.grip == grip &&
      other.gripRadius == gripRadius &&
      other.gripEdge == gripEdge &&
      other.handle == handle &&
      other.turnHandle == turnHandle &&
      other.handleRadius == handleRadius &&
      other.handleEdge == handleEdge &&
      other.axisWidth == axisWidth &&
      other.axisDash == axisDash &&
      other.guideWidth == guideWidth &&
      other.brushWidth == brushWidth &&
      other.comes == comes &&
      other.yields == yields &&
      other.curve == curve &&
      other.scaleFrom == scaleFrom;

  @override
  int get hashCode => Object.hashAll([
    line,
    shadow,
    frameWidth,
    frameDash,
    frameGap,
    frameCap,
    frameRounds,
    frameRadius,
    framesTyping,
    grip,
    gripRadius,
    gripEdge,
    handle,
    turnHandle,
    handleRadius,
    handleEdge,
    axisWidth,
    axisDash,
    guideWidth,
    brushWidth,
    comes,
    yields,
    curve,
    scaleFrom,
  ]);
}

/// What the marks are drawn with.
@internal
abstract final class CanvasMarks {
  /// How far the soft edge reaches.
  static const double _blur = 0.75;

  /// Strokes [path] with its soft edge.
  static void stroke(
    Canvas canvas,
    Path path,
    CanvasMarkTokens tokens, {
    required double width,
    double opacity = 1,
    StrokeCap cap = StrokeCap.butt,
  }) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = cap;
    canvas
      ..drawPath(
        path,
        paint
          ..color = _seen(tokens.shadow, opacity)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, _blur),
      )
      ..drawPath(
        path,
        paint
          ..color = _seen(tokens.line, opacity)
          ..maskFilter = null,
      );
  }

  /// A round handle at [center], its edge half in and half out of [radius].
  static void handle(
    Canvas canvas,
    Offset center,
    CanvasMarkTokens tokens, {
    required Color fill,
    required double radius,
    required double edge,
    double opacity = 1,
  }) {
    canvas.drawCircle(center, radius, Paint()..color = _seen(fill, opacity));
    stroke(
      canvas,
      Path()..addOval(Rect.fromCircle(center: center, radius: radius)),
      tokens,
      width: edge,
      opacity: opacity,
    );
  }

  /// A line that shows what holds something.
  static void guide(
    Canvas canvas,
    Offset from,
    Offset to,
    CanvasMarkTokens tokens, {
    double opacity = 1,
  }) => canvas.drawLine(
    from,
    to,
    Paint()
      ..color = _seen(tokens.line, opacity)
      ..strokeWidth = tokens.guideWidth,
  );

  /// The dashes of [path], each [length] long and [gap] from the next. Around
  /// a closed one they are stretched a little, so that the last meets the
  /// first as any other.
  static Path dashed(Path path, double length, {required double gap}) {
    final whole = length + gap;
    final dashes = Path();
    for (final line in path.computeMetrics()) {
      final pairs = (line.length / whole).round();
      final step = line.isClosed && pairs > 0 ? line.length / pairs : whole;
      if (!step.isFinite || step <= 0) continue;
      for (var at = 0.0; at < line.length; at += step) {
        dashes.addPath(
          line.extractPath(at, at + step * length / whole),
          Offset.zero,
        );
      }
    }
    return dashes;
  }

  static Color _seen(Color color, double opacity) =>
      opacity >= 1 ? color : color.withValues(alpha: color.a * opacity);
}

/// Draws the handles of the selected shape, the line along an arrow, what
/// holds the shape while it is moved, and the brush under a mouse.
final class PaintMarksPainter extends CustomPainter {
  /// Draws the marks of [paint]'s selected shape.
  PaintMarksPainter(this.controller, {this.tokens = const CanvasMarkTokens()})
    : super(
        repaint: Listenable.merge([
          controller.handles,
          controller.guides,
          controller.brushMark,
        ]),
      );

  /// The paint.
  final PaintController controller;

  /// The look.
  final CanvasMarkTokens tokens;

  static const double _leastBrush = 4;

  // These keep still while the others turn around them, so they lie lowest.
  static const Set<PaintHandle> _under = {
    PaintHandle.tail,
    PaintHandle.head,
    PaintHandle.middle,
  };

  @override
  void paint(Canvas canvas, Size size) {
    // A thinner one is not seen under the cursor.
    if (controller.brushMark.value case final mark?
        when mark.width >= _leastBrush) {
      CanvasMarks.stroke(
        canvas,
        Path()..addOval(mark),
        tokens,
        width: tokens.brushWidth,
      );
    }
    for (final PaintGuideLine(:from, :to) in controller.guides.value) {
      CanvasMarks.guide(canvas, from, to, tokens);
    }
    final handles = controller.handles.value;
    if (handles case {
      PaintHandle.tail: final tail,
      PaintHandle.middle: final middle,
      PaintHandle.tip: final tip,
    }) {
      for (final end in [tail, tip]) {
        CanvasMarks.stroke(
          canvas,
          CanvasMarks.dashed(
            Path()
              ..moveTo(middle.dx, middle.dy)
              ..lineTo(end.dx, end.dy),
            tokens.axisDash,
            gap: tokens.axisDash,
          ),
          tokens,
          width: tokens.axisWidth,
        );
      }
    }
    for (final isUnder in [true, false]) {
      for (final MapEntry(key: handle, value: place) in handles.entries) {
        if (_under.contains(handle) != isUnder) continue;
        CanvasMarks.handle(
          canvas,
          place,
          tokens,
          fill: handle == PaintHandle.turn ? tokens.turnHandle : tokens.handle,
          radius: tokens.handleRadius,
          edge: tokens.handleEdge,
        );
      }
    }
  }

  @override
  bool shouldRepaint(PaintMarksPainter oldDelegate) =>
      oldDelegate.controller != controller || oldDelegate.tokens != tokens;
}

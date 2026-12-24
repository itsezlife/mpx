import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:mpx_editor/src/crop/crop.dart';

/// The look of the crop's frame.
@immutable
final class CropFrameTokens {
  /// Creates tokens; the defaults are the preset look.
  const CropFrameTokens({
    this.dim = const Color(0x7F000000),
    this.outline = const Color(0xB2FFFFFF),
    this.outlineWidth = 2,
    this.handle = const Color(0xFFFFFFFF),
    this.handleWidth = 3,
    this.handleLength = 16,
    this.grid = const Color(0xB2FFFFFF),
    this.gridShadow = const Color(0x1A000000),
  });

  /// The look in a window.
  static const CropFrameTokens $Desktop = CropFrameTokens(
    outline: Color(0x7FFFFFFF),
    handleWidth: 4,
    handleLength: 20,
    grid: Color(0x7FFFFFFF),
  );

  /// Over what the crop leaves out.
  final Color dim;

  /// The line around a rectangular frame.
  final Color outline;

  /// The width of [outline].
  final double outlineWidth;

  /// The marks at the corners of a frame that can be resized.
  final Color handle;

  /// How thick the marks are; they reach one [outlineWidth] out of the frame.
  final double handleWidth;

  /// How long the marks are along each side.
  final double handleLength;

  /// The grid's lines.
  final Color grid;

  /// The soft edge of the grid's lines, for a light picture.
  final Color gridShadow;

  /// These tokens with the given fields replaced.
  CropFrameTokens copyWith({
    Color? dim,
    Color? outline,
    double? outlineWidth,
    Color? handle,
    double? handleWidth,
    double? handleLength,
    Color? grid,
    Color? gridShadow,
  }) => CropFrameTokens(
    dim: dim ?? this.dim,
    outline: outline ?? this.outline,
    outlineWidth: outlineWidth ?? this.outlineWidth,
    handle: handle ?? this.handle,
    handleWidth: handleWidth ?? this.handleWidth,
    handleLength: handleLength ?? this.handleLength,
    grid: grid ?? this.grid,
    gridShadow: gridShadow ?? this.gridShadow,
  );

  @override
  bool operator ==(Object other) =>
      other is CropFrameTokens &&
      other.dim == dim &&
      other.outline == outline &&
      other.outlineWidth == outlineWidth &&
      other.handle == handle &&
      other.handleWidth == handleWidth &&
      other.handleLength == handleLength &&
      other.grid == grid &&
      other.gridShadow == gridShadow;

  @override
  int get hashCode => Object.hash(
    dim,
    outline,
    outlineWidth,
    handle,
    handleWidth,
    handleLength,
    grid,
    gridShadow,
  );
}

/// Draws a crop's frame over the picture: the dim around its shape, the
/// outline, the corner marks and the grid. It draws no picture.
///
/// `CropView` has it already; it is public for a canvas that shows the crop
/// among other tools.
final class CropFramePainter extends CustomPainter {
  /// Draws the scene of [crop].
  CropFramePainter(this.crop, {this.tokens = const CropFrameTokens()})
    : super(repaint: crop.scene);

  /// The crop.
  final CropController crop;

  /// The look.
  final CropFrameTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    final scene = crop.scene.value;
    if (scene == null) return;
    final frame = scene.frame;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Offset.zero & size)
          ..addPath(_outlineOf(scene), Offset.zero),
        Paint()..color = tokens.dim,
      );
    _paintGrid(canvas, scene);
    // A round shape is shown by the dim alone.
    if (scene.shape is CropShape$Rect) {
      canvas.drawRect(
        frame,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = tokens.outlineWidth
          ..color = tokens.outline,
      );
    }
    // Not by the scene's handles: they are away during a movement, and the
    // marks would blink.
    if (!crop.frame.isLocked || crop.manner == CropManner.frameOverPicture) {
      canvas.drawPath(_marksOf(frame), Paint()..color = tokens.handle);
    }
    canvas.restore();
  }

  void _paintGrid(Canvas canvas, CropScene scene) {
    if (scene.gridOpacity == 0 || scene.grid.cells == 0) return;
    final frame = scene.frame;
    final cells = scene.grid.cells;
    final lines = Path();
    for (var i = 1; i < cells; i++) {
      final x = frame.left + frame.width * i / cells;
      final y = frame.top + frame.height * i / cells;
      lines
        ..moveTo(x, frame.top)
        ..lineTo(x, frame.bottom)
        ..moveTo(frame.left, y)
        ..lineTo(frame.right, y);
    }
    for (final (color, width) in [
      (tokens.gridShadow, 2.0),
      (tokens.grid, 1.0),
    ]) {
      canvas.drawPath(
        lines,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = color.withValues(alpha: color.a * scene.gridOpacity),
      );
    }
  }

  static Path _outlineOf(CropScene scene) => switch (scene.shape) {
    CropShape$Rect() => Path()..addRect(scene.frame),
    CropShape$Ellipse() => Path()..addOval(scene.frame),
    CropShape$RoundedRect(:final radius) =>
      Path()..addRRect(
        RRect.fromRectAndRadius(
          scene.frame,
          Radius.circular(scene.frame.shortestSide * radius),
        ),
      ),
  };

  // One path of four angles, so that nothing lies over itself.
  Path _marksOf(Rect frame) {
    final outer = frame.inflate(tokens.outlineWidth);
    final (length, width) = (tokens.handleLength, tokens.handleWidth);
    final path = Path();
    for (final (corner, x, y) in [
      (outer.topLeft, 1.0, 1.0),
      (outer.topRight, -1.0, 1.0),
      (outer.bottomRight, -1.0, -1.0),
      (outer.bottomLeft, 1.0, -1.0),
    ]) {
      path.addPolygon([
        for (final (dx, dy) in [
          (0.0, 0.0),
          (length, 0.0),
          (length, width),
          (width, width),
          (width, length),
          (0.0, length),
        ])
          corner + Offset(dx * x, dy * y),
      ], true);
    }
    return path;
  }

  @override
  bool shouldRepaint(CropFramePainter oldDelegate) =>
      oldDelegate.crop != crop || oldDelegate.tokens != tokens;
}

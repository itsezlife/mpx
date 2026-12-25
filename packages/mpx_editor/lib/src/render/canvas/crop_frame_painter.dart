import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/crop/crop.dart';

/// The look of the crop's frame.
@immutable
final class CropFrameTokens {
  /// Creates tokens; the defaults are the preset look.
  const CropFrameTokens({
    this.dim = const Color(0x7F000000),
    this.dimsAll = true,
    this.outline = const Color(0xB2FFFFFF),
    this.outlineWidth = 2,
    this.outlinesShape = false,
    this.handle = const Color(0xFFFFFFFF),
    this.handleWidth = 3,
    this.handleLength = 16,
    this.handleShare = 1,
    this.grid = const Color(0xB2FFFFFF),
    this.gridShadow = const Color(0x1A000000),
  });

  /// The look in a window.
  static const CropFrameTokens $Desktop = CropFrameTokens(
    dimsAll: false,
    outline: Color(0x7FFFFFFF),
    outlinesShape: true,
    handleWidth: 4,
    handleLength: 24,
    handleShare: 0.5,
    grid: Color(0x7FFFFFFF),
    gridShadow: Color(0x00000000),
  );

  /// Over what the crop leaves out.
  final Color dim;

  /// Whether the [dim] is over all of the canvas; else over the picture only,
  /// where something else is seen beside it.
  final bool dimsAll;

  /// The line around the frame.
  final Color outline;

  /// The width of [outline].
  final double outlineWidth;

  /// Whether a round frame has the line along its shape, and the grid cut to
  /// it; else the dim alone shows the shape.
  final bool outlinesShape;

  /// The marks at the corners of a frame that can be resized.
  final Color handle;

  /// How thick the marks are; they reach one [outlineWidth] out of the frame.
  final double handleWidth;

  /// How long the marks are along each side, from their outer end.
  final double handleLength;

  /// How much of a side of the frame one mark takes at the most.
  final double handleShare;

  /// The grid's lines.
  final Color grid;

  /// The soft edge of the grid's lines, for a light picture.
  final Color gridShadow;

  /// These tokens with the given fields replaced.
  CropFrameTokens copyWith({
    Color? dim,
    bool? dimsAll,
    Color? outline,
    double? outlineWidth,
    bool? outlinesShape,
    Color? handle,
    double? handleWidth,
    double? handleLength,
    double? handleShare,
    Color? grid,
    Color? gridShadow,
  }) => CropFrameTokens(
    dim: dim ?? this.dim,
    dimsAll: dimsAll ?? this.dimsAll,
    outline: outline ?? this.outline,
    outlineWidth: outlineWidth ?? this.outlineWidth,
    outlinesShape: outlinesShape ?? this.outlinesShape,
    handle: handle ?? this.handle,
    handleWidth: handleWidth ?? this.handleWidth,
    handleLength: handleLength ?? this.handleLength,
    handleShare: handleShare ?? this.handleShare,
    grid: grid ?? this.grid,
    gridShadow: gridShadow ?? this.gridShadow,
  );

  @override
  bool operator ==(Object other) =>
      other is CropFrameTokens &&
      other.dim == dim &&
      other.dimsAll == dimsAll &&
      other.outline == outline &&
      other.outlineWidth == outlineWidth &&
      other.outlinesShape == outlinesShape &&
      other.handle == handle &&
      other.handleWidth == handleWidth &&
      other.handleLength == handleLength &&
      other.handleShare == handleShare &&
      other.grid == grid &&
      other.gridShadow == gridShadow;

  @override
  int get hashCode => Object.hash(
    dim,
    dimsAll,
    outline,
    outlineWidth,
    outlinesShape,
    handle,
    handleWidth,
    handleLength,
    handleShare,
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
          ..addPath(
            tokens.dimsAll
                ? (Path()..addRect(Offset.zero & size))
                : _pictureOf(scene),
            Offset.zero,
          )
          ..addPath(_outlineOf(scene), Offset.zero),
        Paint()..color = tokens.dim,
      );
    _paintGrid(canvas, scene);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = tokens.outlineWidth
      ..color = tokens.outline;
    if (scene.shape is CropShape$Rect) {
      canvas.drawRect(frame, line);
    } else if (tokens.outlinesShape) {
      canvas.drawPath(_outlineOf(scene), line);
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
    final isCut = switch (scene.shape) {
      CropShape$Rect() => false,
      _ => tokens.outlinesShape,
    };
    if (isCut) {
      canvas
        ..save()
        ..clipPath(_outlineOf(scene));
    }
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
    if (isCut) canvas.restore();
  }

  Path _pictureOf(CropScene scene) {
    final MediaDimensions(:width, :height) = crop.source;
    return Path()..addPolygon([
      for (final (x, y) in [(0, 0), (width, 0), (width, height), (0, height)])
        scene.toCanvas(SourcePoint(x.toDouble(), y.toDouble())),
    ], true);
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
    final CropFrameTokens(handleWidth: width, :handleLength) = tokens;
    double lengthOf(double side) =>
        math.min(handleLength, side * tokens.handleShare + tokens.outlineWidth);
    final (across, down) = (lengthOf(frame.width), lengthOf(frame.height));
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
          (across, 0.0),
          (across, width),
          (width, width),
          (width, down),
          (0.0, down),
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

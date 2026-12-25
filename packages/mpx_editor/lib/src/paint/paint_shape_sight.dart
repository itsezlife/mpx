import 'dart:math' as math;
import 'dart:ui';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/canvas/canvas.dart';
import 'package:mpx_editor/src/paint/paint_shape_edit.dart';
import 'package:mpx_editor/src/paint/paint_shape_recognizer.dart';
import 'package:mpx_editor/src/paint/paint_tool.dart';

/// A shape as the user sees it: on a canvas that may show the picture turned
/// and mirrored, where upright and the rectangle around a shape are not those
/// of source space.
abstract final class PaintShapeSight {
  /// The turn in the picture that looks upright on [view].
  static EditAngle upright(CanvasView view) {
    final up = view.toSource(const Offset(0, -1)) - view.toSource(Offset.zero);
    return EditAngle.radians(up.direction + math.pi / 2);
  }

  /// Whether [view] shows the picture mirrored: a turn goes the other way.
  static bool isMirrored(CanvasView view) =>
      view.matrix[0] * view.matrix[5] < view.matrix[1] * view.matrix[4];

  /// The rectangle around the body of [shape] on [view]; in source space
  /// without one.
  static Rect boundsOf(PaintShape shape, CanvasView? view) {
    Rect? bounds;
    for (final corner in PaintShapeEdit.corners(shape)) {
      final at = (view?.toCanvas(corner) ?? corner) & Size.zero;
      bounds = bounds?.expandToInclude(at) ?? at;
    }
    return bounds!;
  }

  /// The shape that [path] looks like on [view], its line as wide as the
  /// stroke's on average where [size] is the stroke's; null for none.
  static PaintShape? recognize(
    StrokePath path, {
    required CanvasView view,
    required EditColor color,
    required double size,
  }) {
    final found = PaintShapeRecognizer.recognize([
      for (final point in path.points) view.toCanvas(Offset(point.x, point.y)),
    ]);
    if (found == null) return null;
    var widths = 0.0;
    for (final point in path.points) {
      widths += point.width;
    }
    final thickness = size * widths / path.points.length;
    if (found.kind == PaintShapeKind.arrow) {
      return PaintShapeEdit.createArrow(
        tail: view.toSource(found.tail!),
        tip: view.toSource(found.tip!),
        headLength: found.headLength! / view.scale,
        color: color,
        thickness: thickness,
      );
    }
    final turn = isMirrored(view) ? -found.angle : found.angle;
    final shape = PaintShapeEdit.create(
      found.kind,
      center: view.toSource(found.box.center),
      radii: found.box.size / 2 / view.scale,
      angle: EditAngle.radians(upright(view).radians + turn),
      color: color,
      thickness: thickness,
      filled: false,
    );
    return switch (found.tail) {
      final tail? => PaintShapeEdit.drag(
        shape,
        PaintHandle.tail,
        view.toSource(tail),
      ),
      null => shape,
    };
  }
}

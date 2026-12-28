import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

/// How the canvas shows the result now: where it lies, how far it is zoomed,
/// and the map between the picture and the screen.
///
/// Source space is what a recipe is written in (pixels of the upright
/// original); a finger and everything drawn over the picture are in the
/// canvas's own logical pixels.
@immutable
final class CanvasView {
  /// Creates the view.
  const CanvasView({
    required this.size,
    required this.area,
    required this.result,
    required this.matrix,
    this.zoom = 1,
  });

  /// The canvas.
  final Size size;

  /// The part of the canvas nothing covers: where a tool puts what it must
  /// not hide under the bars.
  final Rect area;

  /// Where the result (the picture after its crop) lies; larger than [area]
  /// when zoomed.
  final Rect result;

  /// From source space to the canvas: a column-major 4x4 matrix, as
  /// `Canvas.transform` takes it. It turns and mirrors with the crop.
  final Float64List matrix;

  /// How many times larger than whole in [area] the result is shown.
  final double zoom;

  /// Logical pixels for one source pixel. A size that looks the same at every
  /// zoom, a brush's or a touch slop's, is divided by it.
  double get scale => math.sqrt(matrix[0] * matrix[0] + matrix[1] * matrix[1]);

  /// The place on the canvas of [point] in source space.
  Offset toCanvas(Offset point) => Offset(
    matrix[0] * point.dx + matrix[4] * point.dy + matrix[12],
    matrix[1] * point.dx + matrix[5] * point.dy + matrix[13],
  );

  /// The place in source space of [position] on the canvas; outside of the
  /// picture when the position is.
  Offset toSource(Offset position) {
    // The axes are at right angles and of one length: the inverse is a
    // projection on each.
    final from = position - Offset(matrix[12], matrix[13]);
    final square = matrix[0] * matrix[0] + matrix[1] * matrix[1];
    return Offset(
      (from.dx * matrix[0] + from.dy * matrix[1]) / square,
      (from.dx * matrix[4] + from.dy * matrix[5]) / square,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CanvasView &&
      other.size == size &&
      other.area == area &&
      other.result == result &&
      listEquals(other.matrix, matrix) &&
      other.zoom == zoom;

  @override
  int get hashCode =>
      Object.hash(size, area, result, Object.hashAll(matrix), zoom);

  @override
  String toString() => 'CanvasView($result of $size, zoom $zoom)';
}

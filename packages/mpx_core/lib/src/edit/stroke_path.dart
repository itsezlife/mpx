import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/edit/edit_grid.dart';

/// One point of a stroke: where, in source pixels, and how wide the stroke is
/// there, as a factor of its size.
@immutable
final class StrokePoint {
  /// Creates the point; [width] is not below 0.
  StrokePoint(double x, double y, {double width = 1})
    : x = EditGrid.length(x, 'x'),
      y = EditGrid.length(y, 'y'),
      width = EditGrid.width(width, 'width');

  /// Pixels from the left edge.
  final double x;

  /// Pixels from the top edge.
  final double y;

  /// The stroke's width here, as a factor of its size.
  final double width;

  @override
  bool operator ==(Object other) =>
      other is StrokePoint &&
      other.x == x &&
      other.y == y &&
      other.width == width;

  @override
  int get hashCode => Object.hash(x, y, width);

  @override
  String toString() => 'StrokePoint($x, $y, width: $width)';
}

/// The points one pointer drew, in order: what a paint stroke and a mask
/// stroke share. One point is a dot.
///
/// The points are the input, not a drawn outline: whoever renders the stroke
/// smooths them, at any size, and gets the same picture each time.
@immutable
final class StrokePath {
  /// Creates the path from a copy of [points].
  StrokePath(Iterable<StrokePoint> points) : points = List.unmodifiable(points);

  /// The points, first to last.
  final List<StrokePoint> points;

  /// Whether there is nothing to draw.
  bool get isEmpty => points.isEmpty;

  // Paths hold thousands of points and never change, while a history compares
  // and hashes the recipes that share them after every step.
  late final int _hash = Object.hashAll(points);

  @override
  bool operator ==(Object other) =>
      identical(other, this) ||
      other is StrokePath && listEquals(other.points, points);

  @override
  int get hashCode => _hash;

  @override
  String toString() => 'StrokePath(${points.length} points)';
}

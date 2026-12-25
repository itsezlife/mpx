import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:mpx_core/src/edit/edit_grid.dart';

/// A point in source space.
///
/// Source space is the coordinate space of an edit recipe: the upright
/// picture (its orientation metadata applied), origin at the top left, x to
/// the right, y down, in source pixels. Because it belongs to the untouched
/// original, one recipe fits a reduced preview and the full-size export
/// alike, and a change of crop moves nothing. A point may lie outside the
/// picture: a stroke can start past its edge.
///
/// Coordinates are rounded to 1/64 of a pixel, so equal places are equal
/// values.
@immutable
final class SourcePoint {
  /// Creates the point; throws an [ArgumentError] when a coordinate is not
  /// finite.
  SourcePoint(double x, double y)
    : x = EditGrid.length(x, 'x'),
      y = EditGrid.length(y, 'y');

  /// Pixels from the left edge.
  final double x;

  /// Pixels from the top edge.
  final double y;

  @override
  bool operator ==(Object other) =>
      other is SourcePoint && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'SourcePoint($x, $y)';
}

/// A width and height in source pixels, rounded as [SourcePoint] is and never
/// below one pixel.
@immutable
final class SourceSize {
  /// Creates the size; throws an [ArgumentError] when a side is not finite.
  SourceSize(double width, double height)
    : width = EditGrid.lengthAtLeast(1, width, 'width'),
      height = EditGrid.lengthAtLeast(1, height, 'height');

  /// Pixels across.
  final double width;

  /// Pixels down.
  final double height;

  @override
  bool operator ==(Object other) =>
      other is SourceSize && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(width, height);

  @override
  String toString() => 'SourceSize($width x $height)';
}

/// An angle, clockwise on screen.
///
/// Held in degrees in (-180, 180], rounded to 1/4096 of a degree: a right
/// angle is exactly 90, and a full turn gives back the same value. Radians
/// would hold neither.
extension type const EditAngle._(double _degrees) {
  /// The angle of [degrees], any number of turns.
  EditAngle.degrees(double degrees) : this._(EditGrid.angle(degrees));

  /// The angle of [radians], any number of turns.
  EditAngle.radians(double radians)
    : this._(EditGrid.angle(radians * 180 / math.pi));

  /// No turn.
  static const EditAngle zero = EditAngle._(0);

  /// The angle in degrees, in (-180, 180].
  double get degrees => _degrees;

  /// The angle in radians, in (-π, π].
  double get radians => _degrees * math.pi / 180;
}

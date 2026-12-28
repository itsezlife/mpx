import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// Where the picture lies in the result: the map between source space and
/// what is left after the crop, the mirror and the turns.
///
/// The one place a geometry becomes numbers for drawing. The preview, the
/// still, and a view that needs to know what is under the finger all go
/// through it.
///
/// The result is measured in source pixels too, from its own top left, so
/// neither side depends on the size of a screen or a file.
@immutable
final class EditFrame {
  /// The frame of a picture of [source] size under [geometry]; null keeps
  /// the picture as it is.
  factory EditFrame(MediaDimensions source, GeometryPart? geometry) {
    final part = geometry ?? GeometryPart.full(source);
    final (:width, :height) = (
      width: part.size.width,
      height: part.size.height,
    );
    // The axes of the source as they lie in the result: turned by the wheel,
    // then mirrored, then turned by right angles. Those go by swapping, not
    // by sines, so a turned picture still falls on whole pixels.
    final cos = math.cos(part.angle.radians);
    final sin = math.sin(part.angle.radians);
    var x = ui.Offset(part.mirrored ? -cos : cos, sin);
    var y = ui.Offset(part.mirrored ? sin : -sin, cos);
    for (var turn = 0; turn < part.quarterTurns; turn++) {
      x = ui.Offset(-x.dy, x.dx);
      y = ui.Offset(-y.dy, y.dx);
    }
    final size = part.quarterTurns.isOdd
        ? ui.Size(height, width)
        : ui.Size(width, height);
    final origin =
        size.center(ui.Offset.zero) - x * part.center.x - y * part.center.y;
    return EditFrame._(size: size, x: x, y: y, origin: origin);
  }

  /// The frame of [recipe].
  factory EditFrame.of(EditRecipe recipe) =>
      EditFrame(recipe.source.size, recipe.geometry);

  const EditFrame._({
    required this.size,
    required ui.Offset x,
    required ui.Offset y,
    required ui.Offset origin,
  }) : _x = x,
       _y = y,
       _origin = origin;

  /// The size of the result, in source pixels.
  final ui.Size size;

  // One source pixel right and one down, and the source's corner, all as
  // they lie in the result.
  final ui.Offset _x;
  final ui.Offset _y;
  final ui.Offset _origin;

  /// The place in the result of a [point] in source space.
  ui.Offset toResult(ui.Offset point) =>
      _origin + _x * point.dx + _y * point.dy;

  /// The place in source space of a [point] in the result; outside the
  /// picture when the point is.
  ui.Offset toSource(ui.Offset point) {
    // The axes are at right angles and of length one: the inverse is a
    // projection on each.
    final from = point - _origin;
    return ui.Offset(
      from.dx * _x.dx + from.dy * _x.dy,
      from.dx * _y.dx + from.dy * _y.dy,
    );
  }

  /// Moves [canvas] into source space, so that the result fills a rectangle
  /// of [target] size at the canvas's origin.
  void apply(ui.Canvas canvas, ui.Size target) => canvas
    ..scale(target.width / size.width, target.height / size.height)
    ..transform(
      Float64List(16)
        ..[0] = _x.dx
        ..[1] = _x.dy
        ..[4] = _y.dx
        ..[5] = _y.dy
        ..[10] = 1
        ..[12] = _origin.dx
        ..[13] = _origin.dy
        ..[15] = 1,
    );

  /// The pixels of a still made to [output]: within its longest side, scaled
  /// up to it only when the spec says so.
  MediaDimensions pixelsFor(OutputSpec output) {
    final scale = output.maxSide / size.longestSide;
    final applied = output.upscale ? scale : math.min(scale, 1);
    return MediaDimensions(
      math.max(1, (size.width * applied).round()),
      math.max(1, (size.height * applied).round()),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is EditFrame &&
      other.size == size &&
      other._x == _x &&
      other._y == _y &&
      other._origin == _origin;

  @override
  int get hashCode => Object.hash(size, _x, _y, _origin);

  @override
  String toString() => 'EditFrame(${size.width} x ${size.height})';
}

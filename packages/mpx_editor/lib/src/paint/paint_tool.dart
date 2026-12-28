import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// What a brush is set to. Each brush keeps its own.
@immutable
final class PaintTool {
  /// Creates the setting; [size] is held between 0 and 1.
  PaintTool({required this.color, required double size})
    : size = size.clamp(0, 1).toDouble();

  /// The colour; nothing shows it for a brush that has none.
  final EditColor color;

  /// Where the size control stands, 0 (thinnest) to 1: what that is in pixels
  /// is the policy's `PaintSizes`.
  final double size;

  /// This setting with the given fields replaced.
  PaintTool copyWith({EditColor? color, double? size}) =>
      PaintTool(color: color ?? this.color, size: size ?? this.size);

  @override
  bool operator ==(Object other) =>
      other is PaintTool && other.color == color && other.size == size;

  @override
  int get hashCode => Object.hash(color, size);

  @override
  String toString() =>
      'PaintTool(0x${color.argb.toRadixString(16)}, size: $size)';
}

/// What a brush's size is measured by. The size is always one on screen: at a
/// zoom it takes in less of the picture.
enum PaintSizeUnit {
  /// The width of the whole result on screen.
  width,

  /// The longer side of the whole result on screen.
  longestSide,

  /// A logical pixel.
  pixel,
}

/// The sizes a brush goes through as its size control goes from 0 to 1.
@immutable
final class PaintSizes {
  /// Creates the range from [min] to [max], in parts of [unit].
  const PaintSizes(this.min, this.max, this.unit);

  /// The size at 0.
  final double min;

  /// The size at 1.
  final double max;

  /// What both are measured by.
  final PaintSizeUnit unit;

  /// The width in logical pixels at [size], 0 to 1, over a result that is
  /// [result] logical pixels large when not zoomed.
  double at(double size, Size result) =>
      lerpDouble(min, max, size)! *
      switch (unit) {
        PaintSizeUnit.width => result.width,
        PaintSizeUnit.longestSide => result.longestSide,
        PaintSizeUnit.pixel => 1,
      };

  @override
  bool operator ==(Object other) =>
      other is PaintSizes &&
      other.min == min &&
      other.max == max &&
      other.unit == unit;

  @override
  int get hashCode => Object.hash(min, max, unit);
}

/// The shapes a user can add.
enum PaintShapeKind {
  /// A rectangle.
  rectangle,

  /// An ellipse, a circle at first.
  ellipse,

  /// A star with five points.
  star,

  /// A speech bubble.
  bubble,

  /// An arrow, straight at first.
  arrow,
}

/// A place a selected shape is held at to change it.
enum PaintHandle {
  /// A corner of the box; the opposite one stays.
  topLeft,

  /// A corner of the box; the opposite one stays.
  topRight,

  /// A corner of the box; the opposite one stays.
  bottomLeft,

  /// A corner of the box; the opposite one stays.
  bottomRight,

  /// The middle of the box's top: turns it.
  turn,

  /// A point of a star: sets its size and turns it.
  point,

  /// Where a bubble's tail points, or an arrow starts.
  tail,

  /// Where an arrow points.
  tip,

  /// The middle of an arrow: bends it.
  middle,

  /// The end of an arrow's head: sets its length.
  head,
}

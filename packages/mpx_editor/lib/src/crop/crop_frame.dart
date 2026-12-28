import 'package:flutter/foundation.dart';

/// The crop frame a scenario asks for.
///
/// It is not part of the recipe, and its [shape] is only how the frame is
/// drawn: cutting the result to a shape belongs to the output spec.
@immutable
final class CropFrame {
  /// A frame of any ratio, resized by its handles.
  const CropFrame.free() : ratio = null, shape = const CropShape.rect();

  /// A frame that keeps [ratio], width by height: only the picture under it
  /// moves.
  const CropFrame.locked({
    required double this.ratio,
    this.shape = const CropShape.rect(),
  }) : assert(ratio > 0, 'ratio must be positive.');

  /// The width divided by the height, or null when free.
  final double? ratio;

  /// What the frame is drawn as.
  final CropShape shape;

  /// Whether the ratio is the scenario's and not the user's.
  bool get isLocked => ratio != null;

  @override
  bool operator ==(Object other) =>
      other is CropFrame && other.ratio == ratio && other.shape == shape;

  @override
  int get hashCode => Object.hash(ratio, shape);

  @override
  String toString() => ratio == null
      ? 'CropFrame.free()'
      : 'CropFrame.locked(ratio: $ratio, shape: $shape)';
}

/// The outline a crop frame is drawn with.
@immutable
sealed class CropShape {
  const CropShape();

  /// The frame itself.
  const factory CropShape.rect() = CropShape$Rect;

  /// The ellipse that touches the four sides: a circle in a square frame.
  const factory CropShape.ellipse() = CropShape$Ellipse;

  /// The frame with corners of [radius], a fraction of its shorter side from
  /// 0 to 0.5.
  const factory CropShape.roundedRect(double radius) = CropShape$RoundedRect;
}

/// See [CropShape.rect].
final class CropShape$Rect extends CropShape {
  /// Creates the shape.
  const CropShape$Rect();

  @override
  bool operator ==(Object other) => other is CropShape$Rect;

  @override
  int get hashCode => (CropShape$Rect).hashCode;

  @override
  String toString() => 'CropShape.rect()';
}

/// See [CropShape.ellipse].
final class CropShape$Ellipse extends CropShape {
  /// Creates the shape.
  const CropShape$Ellipse();

  @override
  bool operator ==(Object other) => other is CropShape$Ellipse;

  @override
  int get hashCode => (CropShape$Ellipse).hashCode;

  @override
  String toString() => 'CropShape.ellipse()';
}

/// See [CropShape.roundedRect].
final class CropShape$RoundedRect extends CropShape {
  /// Creates the shape.
  const CropShape$RoundedRect(this.radius)
    : assert(radius >= 0 && radius <= 0.5, 'radius is 0 to 0.5.');

  /// The corners' radius as a fraction of the shorter side.
  final double radius;

  @override
  bool operator ==(Object other) =>
      other is CropShape$RoundedRect && other.radius == radius;

  @override
  int get hashCode => Object.hash(CropShape$RoundedRect, radius);

  @override
  String toString() => 'CropShape.roundedRect($radius)';
}

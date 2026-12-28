import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/edit/edit_color.dart';
import 'package:mpx_core/src/edit/edit_grid.dart';
import 'package:mpx_core/src/edit/source_space.dart';
import 'package:mpx_core/src/edit/stroke_path.dart';

/// What was painted over the picture: strokes and shapes in one list, in
/// drawing order, so what was drawn later lies above.
///
/// It is data to draw again at any size, never pixels. The paint is a layer of
/// its own over the adjusted picture: an eraser stroke clears what the items
/// before it left on that layer, shapes included, and never the picture.
@immutable
final class PaintPart {
  /// Creates the part from a copy of [items]. A stroke without points is left
  /// out.
  PaintPart(Iterable<PaintItem> items)
    : items = List.unmodifiable(
        items.where(
          (item) => switch (item) {
            PaintItem$Stroke(:final path) => !path.isEmpty,
            PaintShape() => true,
          },
        ),
      );

  /// The strokes and shapes, first drawn to last.
  final List<PaintItem> items;

  /// Whether nothing is painted.
  bool get isIdentity => items.isEmpty;

  @override
  bool operator ==(Object other) =>
      identical(other, this) ||
      other is PaintPart && listEquals(other.items, items);

  @override
  int get hashCode => Object.hashAll(items);

  @override
  String toString() => 'PaintPart(${items.length} items)';
}

/// What a stroke is drawn with. The [name] is its identity in a stored recipe.
enum PaintBrush {
  /// A solid line.
  pen,

  /// A see-through line that does not darken where it crosses itself.
  marker,

  /// A glow around a white core.
  neon,

  /// A solid line that ends in an arrow head.
  arrow,

  /// Clears the paint under it.
  eraser(usesColor: false),

  /// Shows the picture under it blurred.
  blur(usesColor: false);

  const PaintBrush({this.usesColor = true});

  /// Whether the stroke's colour shows.
  final bool usesColor;
}

/// One thing painted: a stroke or a shape.
@immutable
sealed class PaintItem {
  const PaintItem();

  /// A stroke along [path].
  factory PaintItem.stroke({
    required PaintBrush brush,
    required EditColor color,
    required double size,
    required StrokePath path,
  }) = PaintItem$Stroke;

  /// A rectangle, an ellipse or a star.
  factory PaintItem.figure({
    required FigureKind kind,
    required ShapeBox box,
    required EditColor color,
    required double thickness,
    required bool filled,
    double rounding,
  }) = PaintShape$Figure;

  /// A speech bubble.
  factory PaintItem.bubble({
    required ShapeBox box,
    required SourcePoint tail,
    required double rounding,
    required EditColor color,
    required double thickness,
    required bool filled,
  }) = PaintShape$Bubble;

  /// An arrow from [tail] to [tip].
  factory PaintItem.arrow({
    required SourcePoint tail,
    required SourcePoint tip,
    required double headLength,
    required EditColor color,
    required double thickness,
    double bend,
  }) = PaintShape$Arrow;

  /// The colour it is drawn in.
  EditColor get color;
}

/// A freehand stroke; see [PaintItem.stroke].
final class PaintItem$Stroke extends PaintItem {
  /// Creates the stroke. A brush that shows no colour takes opaque black, so
  /// two of its strokes do not differ by a colour nobody sees.
  PaintItem$Stroke({
    required this.brush,
    required EditColor color,
    required double size,
    required this.path,
  }) : color = brush.usesColor ? color : const EditColor(0xFF000000),
       size = EditGrid.lengthAtLeast(EditGrid.minLength, size, 'size');

  /// What it is drawn with.
  final PaintBrush brush;

  @override
  final EditColor color;

  /// The width of the line in source pixels, before each point's own factor
  /// and the brush's.
  final double size;

  /// Where it goes.
  final StrokePath path;

  @override
  bool operator ==(Object other) =>
      identical(other, this) ||
      other is PaintItem$Stroke &&
          other.brush == brush &&
          other.color == color &&
          other.size == size &&
          other.path == path;

  @override
  int get hashCode => Object.hash(brush, color, size, path);

  @override
  String toString() => 'PaintItem.stroke(${brush.name}, $size, $path)';
}

/// A shape: a paint item with handles, which can be changed after it is drawn
/// where the editor's policy lets it.
sealed class PaintShape extends PaintItem {
  const PaintShape();

  /// The width of its line in source pixels.
  double get thickness;
}

/// Where a shape with a body sits: a box around its centre, turned.
@immutable
final class ShapeBox {
  /// Creates the box; the radii are not below one pixel.
  ShapeBox({
    required this.center,
    required double radiusX,
    required double radiusY,
    this.angle = EditAngle.zero,
  }) : radiusX = EditGrid.lengthAtLeast(1, radiusX, 'radiusX'),
       radiusY = EditGrid.lengthAtLeast(1, radiusY, 'radiusY');

  /// The centre, about which it turns.
  final SourcePoint center;

  /// Half its width in source pixels, before the turn.
  final double radiusX;

  /// Half its height in source pixels, before the turn.
  final double radiusY;

  /// The turn.
  final EditAngle angle;

  /// This box with the given fields replaced.
  ShapeBox copyWith({
    SourcePoint? center,
    double? radiusX,
    double? radiusY,
    EditAngle? angle,
  }) => ShapeBox(
    center: center ?? this.center,
    radiusX: radiusX ?? this.radiusX,
    radiusY: radiusY ?? this.radiusY,
    angle: angle ?? this.angle,
  );

  @override
  bool operator ==(Object other) =>
      other is ShapeBox &&
      other.center == center &&
      other.radiusX == radiusX &&
      other.radiusY == radiusY &&
      other.angle == angle;

  @override
  int get hashCode => Object.hash(center, radiusX, radiusY, angle);

  @override
  String toString() =>
      'ShapeBox($center, $radiusX x $radiusY, ${angle.degrees}°)';
}

/// The shapes that are only a box. The [name] is its identity in a stored
/// recipe.
enum FigureKind {
  /// A rectangle, its corners rounded or not.
  rectangle,

  /// An ellipse.
  ellipse,

  /// A star with five points.
  star,
}

/// A rectangle, an ellipse or a star; see [PaintItem.figure].
final class PaintShape$Figure extends PaintShape {
  /// Creates the shape; [rounding] is kept for a rectangle only.
  PaintShape$Figure({
    required this.kind,
    required this.box,
    required this.color,
    required double thickness,
    required this.filled,
    double rounding = 0,
  }) : thickness = EditGrid.lengthAtLeast(0, thickness, 'thickness'),
       rounding = switch (kind) {
         FigureKind.rectangle => EditGrid.lengthAtLeast(
           0,
           rounding,
           'rounding',
         ),
         FigureKind.ellipse || FigureKind.star => 0,
       };

  /// Which shape it is.
  final FigureKind kind;

  /// Where it sits.
  final ShapeBox box;

  @override
  final EditColor color;

  @override
  final double thickness;

  /// Whether its inside is filled.
  final bool filled;

  /// The radius of a rectangle's corners in source pixels.
  final double rounding;

  @override
  bool operator ==(Object other) =>
      other is PaintShape$Figure &&
      other.kind == kind &&
      other.box == box &&
      other.color == color &&
      other.thickness == thickness &&
      other.filled == filled &&
      other.rounding == rounding;

  @override
  int get hashCode =>
      Object.hash(kind, box, color, thickness, filled, rounding);

  @override
  String toString() => 'PaintItem.figure(${kind.name}, $box)';
}

/// A speech bubble; see [PaintItem.bubble].
final class PaintShape$Bubble extends PaintShape {
  /// Creates the bubble.
  PaintShape$Bubble({
    required this.box,
    required this.tail,
    required double rounding,
    required this.color,
    required double thickness,
    required this.filled,
  }) : rounding = EditGrid.lengthAtLeast(0, rounding, 'rounding'),
       thickness = EditGrid.lengthAtLeast(0, thickness, 'thickness');

  /// Where its body sits.
  final ShapeBox box;

  /// Where its tail points, in source space: not turned with the box.
  final SourcePoint tail;

  /// The radius of the body's corners in source pixels.
  final double rounding;

  @override
  final EditColor color;

  @override
  final double thickness;

  /// Whether its inside is filled.
  final bool filled;

  @override
  bool operator ==(Object other) =>
      other is PaintShape$Bubble &&
      other.box == box &&
      other.tail == tail &&
      other.rounding == rounding &&
      other.color == color &&
      other.thickness == thickness &&
      other.filled == filled;

  @override
  int get hashCode =>
      Object.hash(box, tail, rounding, color, thickness, filled);

  @override
  String toString() => 'PaintItem.bubble($box, tail: $tail)';
}

/// An arrow, straight or bent; see [PaintItem.arrow].
final class PaintShape$Arrow extends PaintShape {
  /// Creates the arrow; [bend] clamps to [maxBend] either way.
  PaintShape$Arrow({
    required this.tail,
    required this.tip,
    required double headLength,
    required this.color,
    required double thickness,
    double bend = 0,
  }) : bend = EditGrid.fraction(bend, 'bend', min: -maxBend, max: maxBend),
       headLength = EditGrid.lengthAtLeast(0, headLength, 'headLength'),
       thickness = EditGrid.lengthAtLeast(0, thickness, 'thickness');

  /// The furthest an arrow bends, as a fraction of its length.
  static const double maxBend = 0.35;

  /// Where it starts.
  final SourcePoint tail;

  /// Where it points.
  final SourcePoint tip;

  /// How far its middle stands off the straight line from [tail] to [tip], as
  /// a fraction of that line's length: to the right of the direction it
  /// points in when positive. A fraction, so moving either end keeps the bend.
  final double bend;

  /// The length of its head in source pixels.
  final double headLength;

  @override
  final EditColor color;

  @override
  final double thickness;

  /// The point the line passes through halfway.
  SourcePoint get middle => SourcePoint(
    (tail.x + tip.x) / 2 - (tip.y - tail.y) * bend,
    (tail.y + tip.y) / 2 + (tip.x - tail.x) * bend,
  );

  @override
  bool operator ==(Object other) =>
      other is PaintShape$Arrow &&
      other.tail == tail &&
      other.tip == tip &&
      other.bend == bend &&
      other.headLength == headLength &&
      other.color == color &&
      other.thickness == thickness;

  @override
  int get hashCode =>
      Object.hash(tail, tip, bend, headLength, color, thickness);

  @override
  String toString() => 'PaintItem.arrow($tail to $tip, bend: $bend)';
}

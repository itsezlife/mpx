import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

/// What to draw over the picture: the frame of the selected entity and the
/// lines it snapped to. In the canvas's coordinates; never stored. The
/// entities themselves are in the picture.
@immutable
final class EntitiesScene {
  /// Creates the scene.
  const EntitiesScene({this.selection, this.guides = const []});

  /// Where the selected entity is, or the text being edited; null when none
  /// is.
  final EntityBox? selection;

  /// The lines to show.
  final List<EntityGuideLine> guides;

  @override
  bool operator ==(Object other) =>
      other is EntitiesScene &&
      other.selection == selection &&
      listEquals(other.guides, guides);

  @override
  int get hashCode => Object.hash(selection, Object.hashAll(guides));
}

/// Where an entity is on the canvas: a rectangle turned about its middle.
@immutable
final class EntityBox {
  /// Creates the box.
  const EntityBox({
    required this.center,
    required this.size,
    required this.degrees,
    required this.scale,
    required this.isMirrored,
    required this.inset,
  });

  /// Its middle.
  final Offset center;

  /// The entity's size.
  final Size size;

  /// Its turn, clockwise as seen.
  final double degrees;

  /// Logical pixels for one unit of the entity (a source pixel before the
  /// placement's scale): what a field laid over a text is scaled by.
  final double scale;

  /// Whether it is seen flipped left to right.
  final bool isMirrored;

  /// How far the frame lies outside the entity.
  final double inset;

  /// The frame around the entity, before the turn, about [center].
  Rect get frame => Rect.fromCenter(
    center: center,
    width: size.width + 2 * inset,
    height: size.height + 2 * inset,
  );

  /// The middle of the frame's left side, where its handle is.
  Offset get leftHandle => center - _along * (size.width / 2 + inset);

  /// The middle of the frame's right side, where its handle is.
  Offset get rightHandle => center + _along * (size.width / 2 + inset);

  /// The upright rectangle around the turned entity.
  Rect get bounds {
    final (cos, sin) = (_along.dx.abs(), _along.dy.abs());
    return Rect.fromCenter(
      center: center,
      width: size.width * cos + size.height * sin,
      height: size.width * sin + size.height * cos,
    );
  }

  /// Whether [position] is on the entity, or on one at least [least] wide and
  /// high in its place.
  bool contains(Offset position, {double least = 0}) {
    final from = position - center;
    final along = _along;
    final x = from.dx * along.dx + from.dy * along.dy;
    final y = from.dy * along.dx - from.dx * along.dy;
    return x.abs() <= math.max(size.width, least) / 2 &&
        y.abs() <= math.max(size.height, least) / 2;
  }

  Offset get _along => Offset.fromDirection(degrees * math.pi / 180);

  @override
  bool operator ==(Object other) =>
      other is EntityBox &&
      other.center == center &&
      other.size == size &&
      other.degrees == degrees &&
      other.scale == scale &&
      other.isMirrored == isMirrored &&
      other.inset == inset;

  @override
  int get hashCode =>
      Object.hash(center, size, degrees, scale, isMirrored, inset);

  @override
  String toString() => 'EntityBox($center, $size, $degrees°)';
}

/// What an entity can snap to.
enum EntityGuide {
  /// The middle, left to right.
  centerX,

  /// The left edge.
  left,

  /// The right edge.
  right,

  /// The middle, top to bottom.
  centerY,

  /// The top edge.
  top,

  /// The bottom edge.
  bottom,

  /// An angle.
  angle,
}

/// A line that shows what an entity snapped to, across the result.
@immutable
final class EntityGuideLine {
  /// Creates the line.
  const EntityGuideLine(
    this.guide, {
    required this.from,
    required this.to,
    required this.opacity,
  });

  /// What it is the line of.
  final EntityGuide guide;

  /// One end.
  final Offset from;

  /// The other end.
  final Offset to;

  /// How much of it shows, 0 to 1.
  final double opacity;

  @override
  bool operator ==(Object other) =>
      other is EntityGuideLine &&
      other.guide == guide &&
      other.from == from &&
      other.to == to &&
      other.opacity == opacity;

  @override
  int get hashCode => Object.hash(guide, from, to, opacity);
}

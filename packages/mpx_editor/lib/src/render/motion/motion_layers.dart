import 'dart:ui' as ui;

import 'package:mpx_core/mpx_core.dart';

/// Where the one image of what stands still is split, so that what moves lies
/// between its two halves.
///
/// An export has three layers: stills below, what moves, stills above. A still
/// between two things that move has no place of its own, so where the entities
/// alternate and overlap the order cannot be kept whole. The split is then the
/// one that turns the fewest overlapping pairs around; among equal ones the
/// highest, which leaves the least above.
final class MotionLayers {
  const MotionLayers._({
    required this.below,
    required this.moving,
    required this.above,
    required this.keepsOrder,
  });

  /// Splits [entities], the lowest first, of which those in [moving] move.
  /// [sizeOf] is the size of an entity as it is seen, before its turn.
  factory MotionLayers.of(
    List<EditEntity> entities, {
    required Set<EntityId> moving,
    required ui.Size Function(EditEntity entity) sizeOf,
  }) {
    final boxes = [
      for (final entity in entities)
        TurnedBox(
          center: ui.Offset(
            entity.placement.center.x,
            entity.placement.center.y,
          ),
          size: sizeOf(entity),
          angle: entity.placement.angle.radians,
        ),
    ];
    // The pairs a split between them, or not between them, turns around.
    final pairs = [
      for (final (at, entity) in entities.indexed)
        if (!moving.contains(entity.id))
          for (final (other, mover) in entities.indexed)
            if (moving.contains(mover.id) && boxes[at].overlaps(boxes[other]))
              (still: at, mover: other),
    ];
    int broken(int split) => pairs
        .where((pair) => (pair.still < split) != (pair.still < pair.mover))
        .length;

    var split = entities.length;
    var fewest = broken(split);
    for (var at = split - 1; at >= 0 && fewest > 0; at--) {
      if (broken(at) case final count when count < fewest) {
        (split, fewest) = (at, count);
      }
    }
    return MotionLayers._(
      below: [
        for (final entity in entities.take(split))
          if (!moving.contains(entity.id)) entity,
      ],
      moving: [
        for (final entity in entities)
          if (entity is EditEntity$Host && moving.contains(entity.id)) entity,
      ],
      above: [
        for (final entity in entities.skip(split))
          if (!moving.contains(entity.id)) entity,
      ],
      keepsOrder: fewest == 0,
    );
  }

  /// What stands still below everything that moves; the paint is under it.
  final List<EditEntity> below;

  /// What moves, the lowest first.
  final List<EditEntity$Host> moving;

  /// What stands still above everything that moves.
  final List<EditEntity> above;

  /// Whether everything that overlaps lies as the user laid it.
  final bool keepsOrder;
}

/// A rectangle turned about its middle.
final class TurnedBox {
  /// Creates the box.
  TurnedBox({
    required ui.Offset center,
    required ui.Size size,
    required double angle,
  }) : _center = center,
       _across = ui.Offset.fromDirection(angle, size.width / 2),
       _down = ui.Offset.fromDirection(
         angle + 1.5707963267948966,
         size.height / 2,
       );

  final ui.Offset _center;

  // From the middle to the right edge and to the lower one.
  final ui.Offset _across;
  final ui.Offset _down;

  /// Whether the two share an area. Edges that only touch do not.
  bool overlaps(TurnedBox other) =>
      _reaches(other, _across) &&
      _reaches(other, _down) &&
      _reaches(other, other._across) &&
      _reaches(other, other._down);

  // Whether their shadows on [axis] overlap; two boxes are apart when those on
  // one of their own axes do not.
  bool _reaches(TurnedBox other, ui.Offset axis) {
    final length = axis.distance;
    if (length == 0) return false;
    final way = axis / length;
    double along(ui.Offset vector) => vector.dx * way.dx + vector.dy * way.dy;
    final reach =
        along(_across).abs() +
        along(_down).abs() +
        along(other._across).abs() +
        along(other._down).abs();
    return along(other._center - _center).abs() < reach - 1e-6;
  }
}

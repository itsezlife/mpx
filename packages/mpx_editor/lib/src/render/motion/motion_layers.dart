import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entity_text_painter.dart';

/// A host's picture that moves, where it is seen: an entity of its own, or a
/// character of a text.
@immutable
final class MovingPlace {
  /// Places [content] in the middle of [box], in its own shape.
  const MovingPlace({
    required this.content,
    required this.center,
    required this.box,
    required this.angle,
    required this.mirrored,
  });

  /// Places what an entity is as a whole.
  factory MovingPlace.whole(EditEntity$Host entity) => MovingPlace._on(
    entity.placement,
    entity.content,
    ui.Offset.zero,
    ui.Size(entity.baseSize.width, entity.baseSize.height),
  );

  // [at] is from the entity's middle, before the entity is laid down: its
  // pictures are flipped, scaled and turned with it, about its middle.
  factory MovingPlace._on(
    EntityPlacement placement,
    HostContentKey content,
    ui.Offset at,
    ui.Size size,
  ) {
    final x = (placement.mirrored ? -at.dx : at.dx) * placement.scale;
    final y = at.dy * placement.scale;
    final (cos, sin) = (
      math.cos(placement.angle.radians),
      math.sin(placement.angle.radians),
    );
    return MovingPlace(
      content: content,
      center: SourcePoint(
        placement.center.x + x * cos - y * sin,
        placement.center.y + x * sin + y * cos,
      ),
      box: size * placement.scale,
      angle: placement.angle,
      mirrored: placement.mirrored,
    );
  }

  /// Places the pictures of a text with [placement], laid out by [painter].
  static List<MovingPlace> inText(
    EntityPlacement placement,
    EntityTextPainter painter,
  ) => [
    for (final (content, place) in painter.pictures)
      MovingPlace._on(placement, content, place.center, place.size),
  ];

  /// The host's name for it.
  final HostContentKey content;

  /// Its middle, in source space.
  final SourcePoint center;

  /// The room it has, as it is seen, before the turn.
  final ui.Size box;

  /// The turn about [center].
  final EditAngle angle;

  /// Whether it is flipped left to right, before the turn.
  final bool mirrored;

  /// What it covers.
  TurnedBox get covers => TurnedBox(
    center: ui.Offset(center.x, center.y),
    size: box,
    angle: angle.radians,
  );

  @override
  bool operator ==(Object other) =>
      other is MovingPlace &&
      other.content == content &&
      other.center == center &&
      other.box == box &&
      other.angle == angle &&
      other.mirrored == mirrored;

  @override
  int get hashCode => Object.hash(content, center, box, angle, mirrored);

  @override
  String toString() => 'MovingPlace($content, $center, $box, $angle)';
}

/// One entity as the layers see it: what of it stands still, and what moves,
/// which lies over that.
typedef LayeredEntity = ({
  EditEntity entity,

  /// What of it stands still covers; null when nothing of it does.
  TurnedBox? still,

  /// What of it moves.
  List<MovingPlace> moving,

  /// Whether what stands still would hide what moves: a text with a frame,
  /// but not letters alone, which lie beside their emoji.
  bool hides,
});

/// Where the one image of what stands still is split, so that what moves lies
/// between its two halves.
///
/// An export has three layers: stills below, what moves, stills above. A still
/// between two things that move has no place of its own, so where the entities
/// alternate and overlap the order cannot be kept whole. The split is then the
/// one that turns the fewest overlapping pairs around; among equal ones the
/// highest, which leaves the least above.
///
/// A text with an emoji that moves is in two layers: its letters are a still,
/// its emoji lie between. No split is taken that lays a text's own frame over
/// its emoji.
final class MotionLayers {
  const MotionLayers._({
    required this.below,
    required this.moving,
    required this.above,
    required this.keepsOrder,
  });

  /// Splits [entities], the lowest first.
  factory MotionLayers.of(List<LayeredEntity> entities) {
    // The pairs a split between them, or not between them, turns around.
    final pairs = [
      for (final (at, one) in entities.indexed)
        if (one.still case final still?)
          for (final (other, above) in entities.indexed)
            if (at != other &&
                above.moving.any((place) => still.overlaps(place.covers)))
              (still: at, mover: other),
    ];
    int broken(int split) => pairs
        .where((pair) => (pair.still < split) != (pair.still < pair.mover))
        .length;

    final least =
        entities.lastIndexWhere((one) => one.hides && one.moving.isNotEmpty) +
        1;
    var split = entities.length;
    var fewest = broken(split);
    for (var at = split - 1; at >= least && fewest > 0; at--) {
      if (broken(at) case final count when count < fewest) {
        (split, fewest) = (at, count);
      }
    }
    return MotionLayers._(
      below: [
        for (final one in entities.take(split))
          if (one.still != null) one.entity,
      ],
      moving: [for (final one in entities) ...one.moving],
      above: [
        for (final one in entities.skip(split))
          if (one.still != null) one.entity,
      ],
      keepsOrder: fewest == 0,
    );
  }

  /// What stands still below everything that moves; the paint is under it. A
  /// text here is without its emoji that move.
  final List<EditEntity> below;

  /// What moves, the lowest first.
  final List<MovingPlace> moving;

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

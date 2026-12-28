import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';

/// How long something moves by itself, and how.
@immutable
final class PaintMotion {
  /// Creates the motion; one without a [duration] is over at once.
  const PaintMotion(this.duration, [this.curve = Curves.easeOutQuint]);

  /// No motion.
  static const PaintMotion none = PaintMotion(Duration.zero);

  /// From its start to its end.
  final Duration duration;

  /// The way it goes.
  final Curve curve;

  /// How far it is after [elapsed], 0 to 1.
  double at(Duration elapsed) => elapsed >= duration
      ? 1
      : curve.transform(elapsed.inMicroseconds / duration.inMicroseconds);

  @override
  bool operator ==(Object other) =>
      other is PaintMotion &&
      other.duration == duration &&
      other.curve == curve;

  @override
  int get hashCode => Object.hash(duration, curve);
}

/// A finger that rests where it came down paints over everything with the
/// brush in hand: a dot grows from under it to the farthest corner.
///
/// The marker's fill is a stroke like the others', so what it lies over shows
/// through; the eraser clears, and the blur brush blurs the whole picture.
@immutable
final class PaintFill {
  /// Creates the rules; the defaults are Android's.
  const PaintFill({
    this.hold = const Duration(milliseconds: 500),
    this.reach = 6,
    this.confirm = Duration.zero,
    this.motion = const PaintMotion(Duration(milliseconds: 450)),
    this.markerOpacity = 1,
  });

  /// iOS's: the dot can be taken back for a moment.
  static const PaintFill $IOS = PaintFill(
    hold: Duration(milliseconds: 450),
    reach: 2,
    confirm: Duration(milliseconds: 250),
    markerOpacity: 0.7,
  );

  /// How long the finger rests before the dot starts to grow.
  final Duration hold;

  /// How far the finger may go meanwhile, in logical pixels. One that goes
  /// further draws.
  final double reach;

  /// How long after the dot started to grow a finger that lifts or goes on
  /// still takes the fill back.
  final Duration confirm;

  /// The dot's way to the farthest corner.
  final PaintMotion motion;

  /// What the marker's fill has of its colour's alpha.
  final double markerOpacity;

  @override
  bool operator ==(Object other) =>
      other is PaintFill &&
      other.hold == hold &&
      other.reach == reach &&
      other.confirm == confirm &&
      other.motion == motion &&
      other.markerOpacity == markerOpacity;

  @override
  int get hashCode => Object.hash(hold, reach, confirm, motion, markerOpacity);
}

/// A finger that rests at the end of a stroke that looks like a shape is
/// offered the shape; lifted then, it leaves the shape in place of the
/// stroke. One that goes on draws on.
///
/// The shapes are the ones a user can add. A plain line is none of them.
@immutable
final class PaintRecognition {
  /// Creates the rules; the defaults are Android's.
  const PaintRecognition({
    this.pause = const Duration(milliseconds: 150),
    this.reach = 6,
    this.within = const Duration(seconds: 3),
    this.minPoints = 8,
    this.offer = const PaintMotion(Duration(milliseconds: 300)),
    this.motion = const PaintMotion(Duration(milliseconds: 350)),
  });

  /// How long the finger rests.
  final Duration pause;

  /// How far it may go meanwhile, in logical pixels.
  final double reach;

  /// How long after a stroke began it may still become a shape.
  final Duration within;

  /// The fewest points of a stroke that is looked at.
  final int minPoints;

  /// How the offered shape comes up beside the stroke.
  final PaintMotion offer;

  /// How the shape takes the stroke's place.
  final PaintMotion motion;

  @override
  bool operator ==(Object other) =>
      other is PaintRecognition &&
      other.pause == pause &&
      other.reach == reach &&
      other.within == within &&
      other.minPoints == minPoints &&
      other.offer == offer &&
      other.motion == motion;

  @override
  int get hashCode =>
      Object.hash(pause, reach, within, minPoints, offer, motion);
}

/// What the offset of a duplicate is measured by.
enum PaintDuplicateUnit {
  /// The width of the result on screen, both ways.
  result,

  /// The shape's own width and height.
  shape,
}

/// Where the copy of a shape is put: to the right of it and below, as seen.
@immutable
final class PaintDuplicate {
  /// Creates the rule: a [share] of [unit].
  const PaintDuplicate(this.share, this.unit);

  /// How far, as a part of [unit].
  final double share;

  /// What [share] is of.
  final PaintDuplicateUnit unit;

  @override
  bool operator ==(Object other) =>
      other is PaintDuplicate && other.share == share && other.unit == unit;

  @override
  int get hashCode => Object.hash(share, unit);
}

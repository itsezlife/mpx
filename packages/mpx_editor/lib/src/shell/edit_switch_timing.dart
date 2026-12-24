import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';

/// How long the surface takes from one tool to another: two movements, one
/// after the other. What is not there at the end goes first ([leaving]), then
/// comes what was not there before ([arriving]). Nothing can be entered or
/// left while either runs.
@immutable
final class EditSwitchTiming {
  /// Creates the timing.
  const EditSwitchTiming({
    this.leaving = const EditSwitchLeg(),
    this.arriving = const EditSwitchLeg(),
  });

  /// No movement at all, for a user who asked for less motion.
  static const EditSwitchTiming none = EditSwitchTiming(
    leaving: EditSwitchLeg.none,
    arriving: EditSwitchLeg.none,
  );

  /// The change of the bars in a window: they go and come, the picture is in
  /// its place at once.
  static const EditSwitchTiming $Desktop = EditSwitchTiming(
    leaving: EditSwitchLeg(
      bars: Duration(milliseconds: 100),
      controls: Duration(milliseconds: 100),
      picture: Duration.zero,
      curve: Curves.easeInCirc,
    ),
    arriving: EditSwitchLeg(
      bars: Duration(milliseconds: 100),
      controls: Duration(milliseconds: 100),
      picture: Duration.zero,
      curve: Curves.easeOutCirc,
    ),
  );

  /// The first movement.
  final EditSwitchLeg leaving;

  /// The second one.
  final EditSwitchLeg arriving;

  /// This timing with the given fields replaced.
  EditSwitchTiming copyWith({
    EditSwitchLeg? leaving,
    EditSwitchLeg? arriving,
  }) => EditSwitchTiming(
    leaving: leaving ?? this.leaving,
    arriving: arriving ?? this.arriving,
  );

  @override
  bool operator ==(Object other) =>
      other is EditSwitchTiming &&
      other.leaving == leaving &&
      other.arriving == arriving;

  @override
  int get hashCode => Object.hash(leaving, arriving);
}

/// One of the two movements of an [EditSwitchTiming]: it is over when the
/// longest of its parts that moves is.
@immutable
final class EditSwitchLeg {
  /// Creates the movement.
  const EditSwitchLeg({
    this.bars = const Duration(milliseconds: 200),
    this.controls = const Duration(milliseconds: 200),
    this.picture = const Duration(milliseconds: 200),
    this.curve = Curves.easeInOutSine,
  });

  /// Nothing moves.
  static const EditSwitchLeg none = EditSwitchLeg(
    bars: Duration.zero,
    controls: Duration.zero,
    picture: Duration.zero,
  );

  /// The bars around the picture.
  final Duration bars;

  /// The bar and the controls of a tool.
  final Duration controls;

  /// The picture on its way into the tool's frame or back, and what the tool
  /// has over it.
  final Duration picture;

  /// The curve of all of them, of how much is done: while leaving, of how much
  /// is gone.
  final Curve curve;

  /// This movement with the given fields replaced.
  EditSwitchLeg copyWith({
    Duration? bars,
    Duration? controls,
    Duration? picture,
    Curve? curve,
  }) => EditSwitchLeg(
    bars: bars ?? this.bars,
    controls: controls ?? this.controls,
    picture: picture ?? this.picture,
    curve: curve ?? this.curve,
  );

  @override
  bool operator ==(Object other) =>
      other is EditSwitchLeg &&
      other.bars == bars &&
      other.controls == controls &&
      other.picture == picture &&
      other.curve == curve;

  @override
  int get hashCode => Object.hash(bars, controls, picture, curve);
}

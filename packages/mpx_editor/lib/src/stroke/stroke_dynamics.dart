import 'dart:ui';

import 'package:flutter/foundation.dart';

/// How a stroke's width follows the hand: its speed, or a pen's pressure.
///
/// A width is a factor of the stroke's size.
@immutable
final class StrokeDynamics {
  /// Creates the rules.
  const StrokeDynamics({
    required this.slow,
    required this.fast,
    required this.fastSpeed,
    this.settle = const Duration(milliseconds: 125),
    this.lightest = 0.1,
  });

  /// The width of a hand that hardly moves.
  final double slow;

  /// The width at [fastSpeed] and above.
  final double fast;

  /// Logical pixels per millisecond.
  final double fastSpeed;

  /// How long a change of the width by a whole size takes, so that it swells
  /// instead of jumping.
  final Duration settle;

  /// The width of a pen that hardly presses.
  final double lightest;

  /// The width at [speed], in logical pixels per millisecond.
  double atSpeed(double speed) =>
      lerpDouble(slow, fast, (speed / fastSpeed).clamp(0, 1))!;

  /// The width at [pressure], 0 to 1.
  double atPressure(double pressure) =>
      lerpDouble(lightest, 1, pressure.clamp(0, 1))!;

  @override
  bool operator ==(Object other) =>
      other is StrokeDynamics &&
      other.slow == slow &&
      other.fast == fast &&
      other.fastSpeed == fastSpeed &&
      other.settle == settle &&
      other.lightest == lightest;

  @override
  int get hashCode => Object.hash(slow, fast, fastSpeed, settle, lightest);
}

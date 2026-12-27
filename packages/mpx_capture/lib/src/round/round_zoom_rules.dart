import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// How a pinch brings the camera of a round video nearer, and how it goes back
/// once the fingers let go. 1 is the camera's own width; nothing goes under it.
@immutable
final class RoundZoomRules {
  /// Creates rules.
  const RoundZoomRules({
    this.largest = double.infinity,
    this.effort = 1,
    this.followsMoves = false,
    this.back = Duration.zero,
    this.backPerDoubling = Duration.zero,
  }) : assert(largest >= 1, 'largest must be at least 1'),
       assert(effort > 0, 'effort must be positive');

  /// Android: a pinch counts from its beginning and takes some effort, up to
  /// four times; it goes back in one time from anywhere.
  static const RoundZoomRules android = RoundZoomRules(
    largest: 4,
    effort: 1.5,
    back: Duration(milliseconds: 350),
  );

  /// iOS: the zoom follows every move of the fingers as far as the camera
  /// goes, and goes back at one speed, eight doublings a second.
  static const RoundZoomRules ios = RoundZoomRules(
    followsMoves: true,
    backPerDoubling: Duration(milliseconds: 125),
  );

  /// The nearest, whatever the camera can.
  final double largest;

  /// How much further than the zoom the fingers go.
  final double effort;

  /// Whether each move counts from where the zoom is, so that fingers that
  /// went too far turn it at once when they come back. Otherwise the whole
  /// pinch counts.
  final bool followsMoves;

  /// How long it goes back, whatever the zoom.
  final Duration back;

  /// How much longer for every doubling.
  final Duration backPerDoubling;

  /// The zoom after the fingers went [from] one scale of their pinch [to]
  /// another, when it was [zoom] and the camera goes up to [cameraLargest].
  double next(
    double zoom, {
    required double from,
    required double to,
    required double cameraLargest,
  }) {
    final wanted = followsMoves
        ? zoom * math.pow(to / from, 1 / effort)
        : 1 + math.max(0, to - 1) / effort;
    return wanted.clamp(1, math.max(1, math.min(largest, cameraLargest)));
  }

  /// How long [zoom] takes to go back.
  Duration backFrom(double zoom) =>
      back + backPerDoubling * (math.log(math.max(1, zoom)) / math.ln2);

  /// A copy with the given values replaced.
  RoundZoomRules copyWith({
    double? largest,
    double? effort,
    bool? followsMoves,
    Duration? back,
    Duration? backPerDoubling,
  }) => RoundZoomRules(
    largest: largest ?? this.largest,
    effort: effort ?? this.effort,
    followsMoves: followsMoves ?? this.followsMoves,
    back: back ?? this.back,
    backPerDoubling: backPerDoubling ?? this.backPerDoubling,
  );

  @override
  bool operator ==(Object other) =>
      other is RoundZoomRules &&
      other.largest == largest &&
      other.effort == effort &&
      other.followsMoves == followsMoves &&
      other.back == back &&
      other.backPerDoubling == backPerDoubling;

  @override
  int get hashCode =>
      Object.hash(largest, effort, followsMoves, back, backPerDoubling);

  @override
  String toString() =>
      'RoundZoomRules(up to $largest, effort: $effort, '
      'follows: $followsMoves, back: $back + $backPerDoubling a doubling)';
}

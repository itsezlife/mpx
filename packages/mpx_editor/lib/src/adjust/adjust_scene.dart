import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/adjust/adjust_state.dart';

/// What the colour controls draw over the picture, in the canvas's
/// coordinates: places only, no look.
@immutable
sealed class AdjustScene {
  const AdjustScene();
}

/// The region a blur leaves sharp: two circles around [center], or two lines
/// on each side of it.
final class AdjustScene$Blur extends AdjustScene {
  /// Creates the scene.
  const AdjustScene$Blur({
    required this.shape,
    required this.center,
    required this.across,
    required this.inner,
    required this.outer,
    this.held,
  });

  /// Circles or lines.
  final RegionalBlurShape shape;

  /// The middle of the region.
  final Offset center;

  /// The way across a band, one pixel long: a line lies [inner] or [outer]
  /// times it from [center], on both sides, and runs at a right angle to it.
  final Offset across;

  /// From the middle to where the blur begins.
  final double inner;

  /// From the middle to where the blur is whole.
  final double outer;

  /// What a finger holds; null for nothing.
  final AdjustBlurHandle? held;

  @override
  bool operator ==(Object other) =>
      other is AdjustScene$Blur &&
      other.shape == shape &&
      other.center == center &&
      other.across == across &&
      other.inner == inner &&
      other.outer == outer &&
      other.held == held;

  @override
  int get hashCode => Object.hash(shape, center, across, inner, outer, held);

  @override
  String toString() =>
      'AdjustScene.blur(${shape.name}, $center, $inner to $outer, $held)';
}

/// The tone curves over the picture.
///
/// The line of a curve is `ToneCurveTable.of(curves).valueOf(channel, x)`,
/// from the lower left corner of [area] to its upper right one; the five
/// tones are its fifths.
final class AdjustScene$Curves extends AdjustScene {
  /// Creates the scene.
  const AdjustScene$Curves({
    required this.area,
    required this.curves,
    required this.channel,
    this.held,
  });

  /// Where they lie, and where a finger moves them.
  final Rect area;

  /// The curves.
  final ToneCurves curves;

  /// The one that is open.
  final CurveChannel channel;

  /// The tone a finger moves; null for none.
  final ToneLevel? held;

  @override
  bool operator ==(Object other) =>
      other is AdjustScene$Curves &&
      other.area == area &&
      other.curves == curves &&
      other.channel == channel &&
      other.held == held;

  @override
  int get hashCode => Object.hash(area, curves, channel, held);

  @override
  String toString() => 'AdjustScene.curves(${channel.name}, $area, $held)';
}

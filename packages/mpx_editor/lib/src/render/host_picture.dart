import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// Gives the picture of host content [key], no longer than [maxSide] pixels
/// where the host can choose; the receiver disposes it. Null when the host has
/// none.
typedef EntityPicture =
    Future<HostPicture?> Function(HostContentKey key, int maxSide);

/// Draws an animated picture as it is at [time] of its duration, no longer
/// than [maxSide] pixels where the host can choose; the receiver disposes the
/// image.
typedef HostFrameAt = Future<ui.Image> Function(Duration time, int maxSide);

/// A picture of the host's own content: one that stands still, or one that
/// moves and is asked for a moment at a time.
///
/// What it is made from, a file of some format or a drawing, stays the host's.
sealed class HostPicture {
  const HostPicture._();

  /// A picture that stands still.
  const factory HostPicture.still(ui.Image image) = HostPicture$Still;

  /// A picture that moves: [duration] long, then from the start again, drawn
  /// for [frameRate] frames a second.
  ///
  /// [frameAt] is called with one time after another and never again before the
  /// last call ended. The times are those of the frames shown, not of the
  /// host's own: a preview may skip some, and an export asks for 30 a second at
  /// most. The first frame, at zero, is what is shown wherever nothing moves.
  /// [onDispose] is called once, when no more will be asked for: with a frame
  /// still under way only after it, so perhaps after the editor is gone.
  const factory HostPicture.animated({
    required Duration duration,
    required double frameRate,
    required HostFrameAt frameAt,
    VoidCallback? onDispose,
  }) = HostPicture$Animated;

  /// Lets go of it.
  void dispose();
}

/// See [HostPicture.still].
final class HostPicture$Still extends HostPicture {
  /// Creates the picture; [image] goes with it.
  const HostPicture$Still(this.image) : super._();

  /// The picture.
  final ui.Image image;

  @override
  void dispose() => image.dispose();
}

/// See [HostPicture.animated].
final class HostPicture$Animated extends HostPicture {
  /// Creates the picture.
  const HostPicture$Animated({
    required this.duration,
    required this.frameRate,
    required this.frameAt,
    this.onDispose,
  }) : super._();

  /// When it begins again.
  final Duration duration;

  /// How many frames a second it was drawn for.
  final double frameRate;

  /// Draws it at a time.
  final HostFrameAt frameAt;

  /// Called when no more will be asked for.
  final VoidCallback? onDispose;

  /// The frames a second it is shown with where [most] are allowed.
  int rateWithin(int most) =>
      frameRate.isFinite ? frameRate.round().clamp(1, most) : most;

  @override
  void dispose() => onDispose?.call();
}

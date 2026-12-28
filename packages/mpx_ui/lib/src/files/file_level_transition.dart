import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';

/// The form in which one level of a file browser gives way to the next, and
/// back, which is the same motion reversed. How long it takes is the
/// policy's.
@immutable
sealed class FileLevelTransition {
  const FileLevelTransition({required this.curve});

  /// The new level slides in over [FileLevelTransition$SlideFade.shift]
  /// while it fades in; the old one shrinks to
  /// [FileLevelTransition$SlideFade.coveredScale] while it fades out.
  const factory FileLevelTransition.slideFade({
    required Curve curve,
    required double shift,
    required double coveredScale,
  }) = FileLevelTransition$SlideFade;

  /// The new level slides over the old one from the trailing edge, a full
  /// width; the old one moves away under it by
  /// [FileLevelTransition$Push.coveredShift] and darkens by
  /// [FileLevelTransition$Push.coveredDim].
  const factory FileLevelTransition.push({
    required Curve curve,
    required double coveredShift,
    double coveredDim,
  }) = FileLevelTransition$Push;

  /// The curve, either way.
  final Curve curve;
}

/// [FileLevelTransition.slideFade].
final class FileLevelTransition$SlideFade extends FileLevelTransition {
  /// Creates the transition.
  const FileLevelTransition$SlideFade({
    required super.curve,
    required this.shift,
    required this.coveredScale,
  });

  /// How far toward the trailing edge the new level starts, in logical
  /// pixels.
  final double shift;

  /// The old level's scale once it is covered.
  final double coveredScale;
}

/// [FileLevelTransition.push].
final class FileLevelTransition$Push extends FileLevelTransition {
  /// Creates the transition.
  const FileLevelTransition$Push({
    required super.curve,
    required this.coveredShift,
    this.coveredDim = 0,
  });

  /// How far the old level moves toward the leading edge, as a fraction of
  /// the width.
  final double coveredShift;

  /// How much black lies over the old level once it is covered, from 0 to 1.
  final double coveredDim;
}

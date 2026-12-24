import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';

/// How a file browser moves from one level to the next and back. Back is the
/// same motion reversed.
@immutable
sealed class FileLevelTransition {
  const FileLevelTransition({
    required this.duration,
    required this.reverseDuration,
    required this.curve,
  });

  /// The new level slides in over [FileLevelTransition$SlideFade.shift]
  /// while it fades in; the old one shrinks to
  /// [FileLevelTransition$SlideFade.coveredScale] while it fades out.
  const factory FileLevelTransition.slideFade({
    required Duration duration,
    required Duration reverseDuration,
    required Curve curve,
    required double shift,
    required double coveredScale,
  }) = FileLevelTransition$SlideFade;

  /// The new level slides over the old one from the trailing edge, a full
  /// width; the old one moves away under it by
  /// [FileLevelTransition$Push.coveredShift] and darkens by
  /// [FileLevelTransition$Push.coveredDim].
  const factory FileLevelTransition.push({
    required Duration duration,
    required Duration reverseDuration,
    required Curve curve,
    required double coveredShift,
    double coveredDim,
  }) = FileLevelTransition$Push;

  /// How long entering a level takes.
  final Duration duration;

  /// How long going back takes.
  final Duration reverseDuration;

  /// The curve of both.
  final Curve curve;
}

/// [FileLevelTransition.slideFade].
final class FileLevelTransition$SlideFade extends FileLevelTransition {
  /// Creates the transition.
  const FileLevelTransition$SlideFade({
    required super.duration,
    required super.reverseDuration,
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
    required super.duration,
    required super.reverseDuration,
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

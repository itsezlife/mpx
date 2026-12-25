import 'dart:ui';

import 'package:flutter/foundation.dart';

/// What lies over the picture while a subject is picked, on the canvas: a
/// view draws it anew for each value.
@immutable
final class CutoutScene {
  /// Creates the scene.
  const CutoutScene({
    required this.picture,
    required this.subjects,
    required this.elapsed,
    this.picked,
    this.dissolve = 0,
  });

  /// Where the picture lies.
  final Rect picture;

  /// The contour of each subject that can be picked.
  final List<Path> subjects;

  /// For how long the contours have been there: what moves along them goes by
  /// it.
  final Duration elapsed;

  /// The contour of what was picked; null until something is.
  final Path? picked;

  /// How much of all the rest is gone, 0 to 1. It is to look like nothing is
  /// there: covered with what is behind the picture.
  final double dissolve;
}

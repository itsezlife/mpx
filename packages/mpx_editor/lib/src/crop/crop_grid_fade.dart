import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpx_editor/src/crop/crop_motion.dart';
import 'package:mpx_editor/src/crop/crop_policy.dart';

/// The grid's coming and going: it fades in with a gesture, lingers after it
/// and fades out.
///
/// Internal to the engine.
@internal
final class CropGridFade {
  CropGrid _grid = CropGrid.none;
  double _opacity = 0;
  // How long the grid lingers yet; null while it stays or comes.
  Duration? _left;

  /// The lines to draw.
  CropGrid get grid => _grid;

  /// How much of them shows, 0 to 1.
  double get opacity => _opacity;

  /// Whether time changes [opacity].
  bool get needsFrames =>
      _grid != CropGrid.none && (_left != null || _opacity < 1);

  /// Goes at once to [grid], the one of a crop left alone.
  void rest(CropGrid grid) {
    _grid = grid;
    _opacity = grid == CropGrid.none ? 0 : 1;
    _left = null;
  }

  /// A gesture that has [grid] began; without one, nothing changes.
  void show(CropGrid grid, CropMotion motion) {
    if (grid == CropGrid.none) return;
    _grid = grid;
    _left = null;
    if (motion.gridComes == Duration.zero) _opacity = 1;
  }

  /// The gesture ended, and [atRest] is what stays.
  void hide(CropGrid atRest, CropMotion motion) {
    if (_grid == CropGrid.none || _left != null) return;
    if (atRest != CropGrid.none ||
        motion.gridLinger + motion.gridFade == Duration.zero) {
      rest(atRest);
    } else {
      _left = motion.gridLinger;
    }
  }

  /// Lets [elapsed] pass.
  void advance(Duration elapsed, CropMotion motion) {
    if (!needsFrames) return;
    final left = _left;
    if (left == null) {
      _opacity = math.min(1, _opacity + _share(elapsed, motion.gridComes));
    } else if (elapsed < left) {
      _left = left - elapsed;
    } else {
      _left = Duration.zero;
      _opacity -= _share(elapsed - left, motion.gridFade);
      // Shares of a whole do not add up to it.
      if (_opacity < 1e-9) rest(CropGrid.none);
    }
  }

  static double _share(Duration elapsed, Duration whole) =>
      whole == Duration.zero
      ? 1
      : elapsed.inMicroseconds / whole.inMicroseconds;
}

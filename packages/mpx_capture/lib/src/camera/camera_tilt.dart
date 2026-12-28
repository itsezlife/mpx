import 'dart:math' as math;

import 'package:mpx_core/mpx_core.dart';

/// How far a photo leans, from how the device was held at the shutter.
abstract final class CameraTilt {
  /// Past this share of gravity through the screen the device lies flat:
  /// what is left along the screen is noise, not a direction.
  static const double _flat = 0.875;

  /// A lean below this many degrees is a level photo.
  static const double _level = 0.1;

  /// From this many degrees on, the photo was held another way than it was
  /// saved: no fine turn levels it.
  static const double _quarterEdge = 45;

  /// The turn that levels a photo, or null when it is level, or when how it
  /// leans is not known.
  ///
  /// [up] points away from the ground in the device's own axes: x to its
  /// right side, y to its top edge, z out of the screen, in any unit.
  /// [quarterTurns] is the way the photo was saved: right angles clockwise
  /// the device counts as turned from its natural orientation. A photo that
  /// [facesUser] (a front camera's, not mirrored) sees the device from the
  /// other side, so it leans the other way.
  static EditAngle? levelAngle({
    required (double x, double y, double z) up,
    required int quarterTurns,
    bool facesUser = false,
  }) {
    final (x, y, z) = up;
    final length = math.sqrt(x * x + y * y + z * z);
    if (length == 0 || z.abs() > _flat * length) return null;
    // Clockwise the device is turned: its left side up is 90 degrees.
    final held = math.atan2(-x, y) * 180 / math.pi;
    final lean = EditAngle.degrees(held - 90 * quarterTurns).degrees;
    if (lean.abs() < _level || lean.abs() >= _quarterEdge) return null;
    // The device turned clockwise sees the scene turned counter-clockwise;
    // turning the photo clockwise as far undoes it.
    return EditAngle.degrees(facesUser ? -lean : lean);
  }
}

import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:mpx_editor/src/crop/crop_scene.dart';

/// The rule a handle drag follows from its start to its end.
///
/// Internal to the engine.
@internal
@immutable
final class CropResize {
  /// Creates the rule.
  const CropResize({
    required this.handle,
    required this.start,
    required this.limits,
    required this.minSize,
    this.ratio,
  });

  /// The held handle.
  final CropHandle handle;

  /// The frame as the drag began.
  final Rect start;

  /// What the frame may not leave.
  final Rect limits;

  /// The smallest frame; one that began smaller may stay as it was.
  final Size minSize;

  /// The locked width by height; null when free.
  final double? ratio;

  /// The frame after the finger moved by [delta] in all.
  Rect at(Offset delta) {
    final growth = Size(delta.dx * handle.x, delta.dy * handle.y);
    final size = switch (ratio) {
      null => Size(
        _between(
          start.width + growth.width,
          minSize.width,
          start.width,
          _roomAcross,
        ),
        _between(
          start.height + growth.height,
          minSize.height,
          start.height,
          _roomDown,
        ),
      ),
      final ratio => _locked(growth, ratio),
    };
    final (left, top) = (
      switch (handle.x) {
        < 0 => start.right - size.width,
        > 0 => start.left,
        _ => start.center.dx - size.width / 2,
      },
      switch (handle.y) {
        < 0 => start.bottom - size.height,
        > 0 => start.top,
        _ => start.center.dy - size.height / 2,
      },
    );
    return Rect.fromLTWH(left, top, size.width, size.height);
  }

  // The side the finger moved further decides, and the other follows; an
  // edge grows the sides beside it about their middle.
  Size _locked(Size growth, double ratio) {
    final byHeight = growth.height * ratio;
    final width =
        start.width +
        (growth.width.abs() >= byHeight.abs() ? growth.width : byHeight);
    final room = math.min(
      handle.x == 0 ? _roomAbout(start.center.dx, across: true) : _roomAcross,
      (handle.y == 0 ? _roomAbout(start.center.dy, across: false) : _roomDown) *
          ratio,
    );
    final least = math.max(minSize.width, minSize.height * ratio);
    final result = _between(width, least, start.width, room);
    return Size(result, result / ratio);
  }

  double get _roomAcross => switch (handle.x) {
    < 0 => start.right - limits.left,
    > 0 => limits.right - start.left,
    _ => start.width,
  };

  double get _roomDown => switch (handle.y) {
    < 0 => start.bottom - limits.top,
    > 0 => limits.bottom - start.top,
    _ => start.height,
  };

  double _roomAbout(double center, {required bool across}) =>
      2 *
      (across
          ? math.min(center - limits.left, limits.right - center)
          : math.min(center - limits.top, limits.bottom - center));

  // What the drag began at always stays reachable, whatever the limits say.
  static double _between(
    double value,
    double least,
    double start,
    double most,
  ) => value.clamp(math.min(least, start), math.max(most, start)).toDouble();
}

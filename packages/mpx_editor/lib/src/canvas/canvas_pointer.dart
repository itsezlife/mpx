import 'dart:ui';

import 'package:flutter/foundation.dart';

/// Where one pointer is, as the canvas hands it to a tool.
@immutable
final class CanvasPointer {
  /// Creates the pointer.
  const CanvasPointer(
    this.id,
    this.position, {
    this.kind = PointerDeviceKind.touch,
    this.time = Duration.zero,
    this.pressure,
    this.isSecondary = false,
  });

  /// Tells it from the other pointers that are down.
  final int id;

  /// Where it is on the canvas. `CanvasView.toSource` says where that is in
  /// the picture.
  final Offset position;

  /// What the user points with.
  final PointerDeviceKind kind;

  /// When it was there, on a clock whose start says nothing: for speeds.
  final Duration time;

  /// How hard it presses, 0 to 1; null for a device that cannot tell.
  final double? pressure;

  /// Whether it is the button that opens menus, a mouse's right one.
  final bool isSecondary;

  @override
  bool operator ==(Object other) =>
      other is CanvasPointer &&
      other.id == id &&
      other.position == position &&
      other.kind == kind &&
      other.time == time &&
      other.pressure == pressure &&
      other.isSecondary == isSecondary;

  @override
  int get hashCode =>
      Object.hash(id, position, kind, time, pressure, isSecondary);

  @override
  String toString() => 'CanvasPointer($id, $position, ${kind.name})';
}

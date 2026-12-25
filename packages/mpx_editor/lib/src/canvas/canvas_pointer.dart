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
    this.isConstrained = false,
    this.isStretching = false,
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

  /// Whether the key that keeps lines straight and sides even is held: Shift.
  final bool isConstrained;

  /// Whether the key that lets width and height go apart is held: Ctrl, on an
  /// Apple system Cmd.
  final bool isStretching;

  @override
  bool operator ==(Object other) =>
      other is CanvasPointer &&
      other.id == id &&
      other.position == position &&
      other.kind == kind &&
      other.time == time &&
      other.pressure == pressure &&
      other.isSecondary == isSecondary &&
      other.isConstrained == isConstrained &&
      other.isStretching == isStretching;

  @override
  int get hashCode => Object.hash(
    id,
    position,
    kind,
    time,
    pressure,
    isSecondary,
    isConstrained,
    isStretching,
  );

  @override
  String toString() => 'CanvasPointer($id, $position, ${kind.name})';
}

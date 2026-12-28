import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

/// Holds a pointer from the moment it comes down, when it is taken.
class EditorHoldRecognizer extends OneSequenceGestureRecognizer {
  /// Whether the pointer that came down is taken.
  bool Function(PointerDownEvent event)? onDown;

  /// The pointer that is held moved to a place across.
  void Function(int pointer, double position)? onMove;

  /// It left the screen.
  ValueChanged<int>? onUp;

  /// It was taken away by something else.
  ValueChanged<int>? onCancel;

  int? _held;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_held != null || !(onDown?.call(event) ?? false)) return;
    super.addAllowedPointer(event);
    _held = event.pointer;
    resolve(GestureDisposition.accepted);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _held) return;
    switch (event) {
      case PointerMoveEvent():
        onMove?.call(event.pointer, event.localPosition.dx);
      case PointerUpEvent():
        _held = null;
        onUp?.call(event.pointer);
      case PointerCancelEvent():
        _held = null;
        onCancel?.call(event.pointer);
    }
    stopTrackingIfPointerNoLongerDown(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'hold';
}

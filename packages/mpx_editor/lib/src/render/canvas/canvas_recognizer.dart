import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:mpx_editor/src/canvas/canvas.dart';
import 'package:mpx_editor/src/render/canvas/edit_canvas_controller.dart';

/// Hands the pointers of the canvas to its controller, and wins the gesture
/// arena as soon as one is of use there: a stroke that starts at the screen's
/// edge is not a swipe back, and a pan of the picture does not turn the
/// host's page. What is of no use stays the host's.
///
/// Internal to the canvas.
@internal
final class CanvasRecognizer extends OneSequenceGestureRecognizer {
  /// Creates the recognizer for [canvas].
  CanvasRecognizer({required this.canvas, super.debugOwner});

  /// What gets the pointers.
  EditCanvasController canvas;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    final isTaken = canvas.pointerDown(
      pointerOf(event),
      pans: event.buttons == kMiddleMouseButton,
    );
    // A second finger takes the first with it: both move the picture.
    if (isTaken) resolve(GestureDisposition.accepted);
  }

  @override
  void addAllowedPointerPanZoom(PointerPanZoomStartEvent event) {
    super.addAllowedPointerPanZoom(event);
    startTrackingPointer(event.pointer, event.transform);
    if (canvas.startTransform(event.localPosition)) {
      resolvePointer(event.pointer, GestureDisposition.accepted);
    } else {
      _end(event.pointer);
    }
  }

  @override
  void handleEvent(PointerEvent event) {
    switch (event) {
      case PointerMoveEvent():
        canvas.pointerMove(pointerOf(event));
      case PointerUpEvent():
        canvas.pointerUp(pointerOf(event));
        _end(event.pointer);
      case PointerCancelEvent():
        canvas.pointerCancel(event.pointer);
        _end(event.pointer);
      case PointerPanZoomUpdateEvent():
        canvas.updateTransform(
          pan: event.localPan,
          scale: event.scale,
          rotation: event.rotation,
        );
      case PointerPanZoomEndEvent():
        canvas.endTransform();
        _end(event.pointer);
    }
  }

  // Rejected before the arena is swept: it would give the tap to the first
  // member, and that is the canvas, which had no use for it. For an accepted
  // pointer it is too late to change anything.
  void _end(int pointer) {
    resolvePointer(pointer, GestureDisposition.rejected);
    stopTrackingPointer(pointer);
  }

  @override
  void rejectGesture(int pointer) {
    // The host's gesture won it.
    canvas.pointerCancel(pointer);
    stopTrackingPointer(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'canvas';

  /// [event] as a tool sees it.
  static CanvasPointer pointerOf(PointerEvent event) => CanvasPointer(
    event.pointer,
    event.localPosition,
    kind: event.kind,
    time: event.timeStamp,
    pressure: event.pressureMax > event.pressureMin
        ? ((event.pressure - event.pressureMin) /
                  (event.pressureMax - event.pressureMin))
              .clamp(0, 1)
              .toDouble()
        : null,
    isSecondary: event.buttons & kSecondaryButton != 0,
    isConstrained: HardwareKeyboard.instance.isShiftPressed,
    isStretching: switch (defaultTargetPlatform) {
      TargetPlatform.macOS ||
      TargetPlatform.iOS => HardwareKeyboard.instance.isMetaPressed,
      _ => HardwareKeyboard.instance.isControlPressed,
    },
  );
}

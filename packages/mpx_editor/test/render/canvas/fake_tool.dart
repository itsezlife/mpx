import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_editor/mpx_editor.dart';

/// A tool that writes down what the canvas tells it. It takes as many
/// pointers at once as [takes] says.
final class FakeTool with CanvasTool {
  FakeTool({
    this.takes = 1,
    this.takesTransform = false,
    this.takesScroll = false,
    Float64List? placement,
    this.cursor = MouseCursor.defer,
  }) : placement = placement == null ? null : ValueNotifier(placement);

  final int takes;
  final bool takesTransform;
  final bool takesScroll;
  final MouseCursor cursor;
  final List<String> log = [];
  final Set<int> _held = {};
  CanvasView? view;

  @override
  final ValueNotifier<Float64List?>? placement;

  @override
  final ValueNotifier<bool> needsFrames = ValueNotifier(false);

  @override
  void viewChanged(CanvasView? view) {
    this.view = view;
    log.add(view == null ? 'left' : 'view');
  }

  @override
  bool pointerDown(CanvasPointer pointer) {
    final isTaken = _held.length < takes;
    if (isTaken) _held.add(pointer.id);
    log.add('down ${pointer.id}${isTaken ? '' : ' no'}');
    return isTaken;
  }

  @override
  void pointerMove(CanvasPointer pointer) => log.add('move ${pointer.id}');

  @override
  void pointerUp(CanvasPointer pointer) {
    _held.remove(pointer.id);
    log.add('up ${pointer.id}');
  }

  @override
  void pointerCancel(int pointer) {
    _held.remove(pointer);
    log.add('cancel $pointer');
  }

  @override
  MouseCursor hover(CanvasPointer? pointer) {
    log.add(pointer == null ? 'hover none' : 'hover');
    return pointer == null ? MouseCursor.defer : cursor;
  }

  @override
  bool startTransform(Offset focus) {
    log.add('transform');
    return takesTransform;
  }

  @override
  void endTransform() => log.add('transform end');

  @override
  bool scroll(Offset position, Offset delta) {
    log.add('scroll');
    return takesScroll;
  }

  @override
  void advance(Duration elapsed) => log.add('${elapsed.inMilliseconds} ms');
}

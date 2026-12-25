/// What an engine and the canvas know of each other: the canvas drives a
/// `CanvasTool` with `CanvasPointer`s and tells it the `CanvasView` it works
/// on. Under the engines, so that they meet it without knowing a widget, the
/// render or a sibling. What two of them do alike, snapping, is here too.
library;

export 'canvas_pointer.dart';
export 'canvas_snapping.dart';
export 'canvas_tool.dart';
export 'canvas_view.dart';

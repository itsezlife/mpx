import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_editor/src/canvas/canvas_pointer.dart';
import 'package:mpx_editor/src/canvas/canvas_view.dart';

/// What an engine meets to be worked on the canvas with fingers, a pen or a
/// mouse. The canvas drives one at a time.
///
/// **Who gets a gesture.** Every pointer that comes down is offered to the
/// tool first ([pointerDown]). A second finger the tool does not take is the
/// canvas's: it cancels the pointers the tool holds ([pointerCancel]), and
/// zooms and moves the picture until every finger is up. So a tool that draws
/// with one finger takes the first pointer and refuses the second; one that
/// pinches something of its own takes both. A trackpad's gesture and a scroll
/// go the same way.
///
/// **What it draws over the picture** (handles, guides, a brush's outline) is
/// not here: an engine knows no look. It publishes places in the canvas's
/// coordinates, worked out from the [CanvasView] it was given, and the render
/// layer has a view that draws them.
///
/// Mix it in; what has a body here is for tools that need it.
mixin CanvasTool {
  /// The canvas shows the picture as [view] from now on: its size, its bars,
  /// the crop or the zoom changed. Null when the tool leaves the canvas, which
  /// ends what is going on.
  ///
  /// Never called during a build.
  void viewChanged(CanvasView? view);

  /// Where the tool itself puts the whole picture, from source space to the
  /// canvas; null for a tool that works over the result as the canvas shows
  /// it.
  ///
  /// With one, the canvas draws the picture there before its crop, does not
  /// zoom, and leaves every gesture to the tool. The value is null until the
  /// tool has a view.
  ValueListenable<Float64List?>? get placement => null;

  // --- Pointers ---------------------------------------------------------------

  /// A pointer came down. Returns whether the tool takes it; the moves and
  /// the end of one it does not take are not told.
  ///
  /// Take a pointer to be ignored too, when it should not move the picture.
  bool pointerDown(CanvasPointer pointer);

  /// A taken pointer moved.
  void pointerMove(CanvasPointer pointer);

  /// A taken pointer went up.
  void pointerUp(CanvasPointer pointer);

  /// A taken pointer was taken away, by the system or because a second finger
  /// moves the picture. What it was doing leaves no trace.
  void pointerCancel(int pointer);

  /// A mouse or a pen moved over the canvas without touching it, or left it
  /// (null). Returns the cursor to show.
  MouseCursor hover(CanvasPointer? pointer) => MouseCursor.defer;

  // --- Trackpad and scroll ----------------------------------------------------

  /// A trackpad gesture began at [focus]. Returns whether the tool takes it.
  bool startTransform(Offset focus) => false;

  /// The taken trackpad gesture is at [pan], [scale] and [rotation] (in
  /// radians, clockwise), all since its start.
  void updateTransform({
    Offset pan = Offset.zero,
    double scale = 1,
    double rotation = 0,
  }) {}

  /// The taken trackpad gesture ended.
  void endTransform() {}

  /// A scroll by [delta] at [position]. Returns whether the tool takes it;
  /// otherwise it zooms the canvas.
  bool scroll(Offset position, Offset delta) => false;

  // --- Time -------------------------------------------------------------------

  /// Whether time moves something: while true the canvas calls [advance]
  /// every frame. Null for a tool nothing moves in by itself.
  ValueListenable<bool>? get needsFrames => null;

  /// Lets [elapsed] pass since the last call.
  void advance(Duration elapsed) {}
}

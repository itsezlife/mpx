import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:mpx_editor/src/canvas/canvas.dart';
import 'package:mpx_editor/src/policy/edit_environment.dart';
import 'package:mpx_editor/src/render/canvas/edit_canvas_policy.dart';
import 'package:mpx_editor/src/render/edit_frame.dart';

/// The canvas without its widget: where the result lies, its zoom, and who
/// gets a gesture, the active [tool] or the zoom.
///
/// `EditCanvas` feeds it. A host with a surface of its own calls [layout],
/// passes pointers on, and calls [advance] each frame while [needsFrames].
final class EditCanvasController {
  /// Creates the canvas of a result of [frame], worked on with [tool].
  /// [policy] is the platform's when null.
  EditCanvasController({
    required EditFrame frame,
    CanvasTool? tool,
    EditCanvasPolicy? policy,
  }) : _frame = frame,
       policy = policy ?? _platformPolicy {
    _center = frame.size.center(Offset.zero);
    this.tool = tool;
  }

  static EditCanvasPolicy get _platformPolicy =>
      EditCanvasPolicy.forEnvironment(
        EditEnvironment(
          platform: EditPlatform.from(defaultTargetPlatform),
          width: EditWidthClass.narrow,
          input: EditInputClass.forPlatform(defaultTargetPlatform),
        ),
      );

  /// The scroll one notch of a mouse's wheel gives, about; a smaller one, of
  /// a smooth wheel, zooms by its share.
  static const double _notch = 40;

  /// How long nothing comes after a pinch that is told in shares.
  static const Duration _pinchRests = Duration(milliseconds: 150);

  /// How it zooms; another one holds from the next gesture on.
  EditCanvasPolicy policy;

  /// Whether the picture jumps to where it comes back to, for a user who
  /// asked for less motion.
  bool reducesMotion = false;

  final ValueNotifier<CanvasView?> _view = ValueNotifier(null);
  final ValueNotifier<Float64List?> _placement = ValueNotifier(null);
  final ValueNotifier<bool> _needsFrames = ValueNotifier(false);
  bool _isDisposed = false;

  // The canvas that drives a tool. When a layout moves the canvas to another
  // place of the tree, the new one has the tool before the old one goes, and
  // the old one must not take it away.
  static final Expando<EditCanvasController> _drivers = Expando();

  EditFrame _frame;
  Size? _size;
  EdgeInsets _padding = EdgeInsets.zero;
  CanvasTool? _tool;

  // What lies in the middle of the area, in the result's own pixels, and how
  // large: both hold when the canvas changes its size.
  double _zoom = 1;
  late Offset _center;

  // Every pointer that is down and of use, by who has it: the tool, or the
  // canvas. The canvas's move the picture once there is a grip.
  final Map<int, Offset> _toolPointers = {};
  final Map<int, Offset> _ownPointers = {};
  _Grip? _grip;
  _Return? _return;
  // Whose the trackpad's gesture is.
  bool _toolTransforms = false;
  // The gesture made of the shares of [scaleBy].
  _Pinch? _pinch;

  /// How the result lies now; null before the first [layout]. It is the one
  /// the [tool] was given.
  ValueListenable<CanvasView?> get view => _view;

  /// Where the [tool] puts the whole picture, from source space to the canvas;
  /// null while the result is shown as [view] says.
  ValueListenable<Float64List?> get placement => _placement;

  /// Whether time moves something: while true, call [advance] every frame.
  ValueListenable<bool> get needsFrames => _needsFrames;

  /// The shape of the result and where the picture lies in it: the preview's.
  EditFrame get frame => _frame;
  set frame(EditFrame frame) {
    if (_isDisposed || frame == _frame) return;
    // Another crop is another picture: a place in the old result means
    // nothing in it, unless it only moved.
    if (frame.size != _frame.size) {
      _center = frame.size.center(Offset.zero);
      _grip = null;
      if (!_toolTransforms) _pinch = null;
      _return = null;
      _updateNeedsFrames();
    }
    _frame = frame;
    _publish();
  }

  /// What is worked on the picture with; null for looking at it. The one that
  /// goes loses its pointers and its view first. The zoom stays: see
  /// [resetZoom].
  ///
  /// It calls the tool's listeners, so set it outside of a build.
  CanvasTool? get tool => _tool;
  set tool(CanvasTool? tool) {
    if (tool == _tool || _isDisposed) return;
    final old = _tool;
    _cancelToolPointers();
    if (_toolTransforms) endTransform();
    _unlisten();
    if (old != null && _drives(old)) {
      _drivers[old] = null;
      if (_view.value != null) old.viewChanged(null);
    }
    _tool = tool;
    if (tool != null) {
      _drivers[tool] = this;
      tool.needsFrames?.addListener(_updateNeedsFrames);
      tool.placement?.addListener(_updatePlacement);
      if (_view.value case final view?) tool.viewChanged(view);
    }
    _updateNeedsFrames();
    _updatePlacement();
  }

  bool _drives(CanvasTool tool) => identical(_drivers[tool], this);

  void _unlisten() {
    _tool?.needsFrames?.removeListener(_updateNeedsFrames);
    _tool?.placement?.removeListener(_updatePlacement);
  }

  /// Gives the canvas's [size], and the [padding] that bars cover; null when
  /// it is gone. It calls the tool's listeners, so call it outside of a
  /// build.
  void layout(Size? size, {EdgeInsets padding = EdgeInsets.zero}) {
    if (_isDisposed || size == _size && padding == _padding) return;
    _size = size;
    _padding = padding;
    final area = size == null ? null : padding.deflateRect(Offset.zero & size);
    if (area != null && area.width > 0 && area.height > 0 && _grip == null) {
      // Another shape shows another part: what was at an edge may be past it.
      if (_return case final way?) {
        _zoom = way.zoom;
        _center = way.center;
        _return = null;
        _updateNeedsFrames();
      }
      _center = _inside(area, _center, _zoom);
    }
    _publish();
  }

  /// How the result would lie on a canvas of [size]; null when [padding]
  /// leaves nothing of it. For drawing at a size [layout] does not know yet.
  CanvasView? viewOn(Size size, {EdgeInsets padding = EdgeInsets.zero}) {
    final area = padding.deflateRect(Offset.zero & size);
    if (area.width <= 0 || area.height <= 0) return null;
    final fit = _fitIn(area);
    final scale = fit * _zoom;
    final shown = _pulled(area);
    final result = area.center - shown * scale & _frame.size * scale;
    // The frame's own axes, scaled, with the source's corner where it falls.
    final origin = result.topLeft + _frame.toResult(Offset.zero) * scale;
    Offset axis(Offset unit) =>
        (_frame.toResult(unit) - _frame.toResult(Offset.zero)) * scale;
    final (x, y) = (axis(const Offset(1, 0)), axis(const Offset(0, 1)));
    return CanvasView(
      size: size,
      area: area,
      result: result,
      matrix: Float64List(16)
        ..[0] = x.dx
        ..[1] = x.dy
        ..[4] = y.dx
        ..[5] = y.dy
        ..[10] = 1
        ..[12] = origin.dx
        ..[13] = origin.dy
        ..[15] = 1,
      zoom: _zoom,
    );
  }

  /// Brings the picture back whole: before a tool with a frame of its own,
  /// and when a tool that was zoomed into is left.
  void resetZoom() {
    _endPinch();
    _grip = null;
    _ownPointers.clear();
    _returnTo(1, _frame.size.center(Offset.zero));
    _publish();
  }

  /// Lets [elapsed] pass since the last call.
  void advance(Duration elapsed) {
    final tool = _tool;
    if (tool?.needsFrames?.value ?? false) tool!.advance(elapsed);
    if (_pinch case final pinch?) {
      pinch.rested += elapsed;
      if (pinch.rested >= _pinchRests) _endPinch();
    }
    final way = _return;
    if (way == null) return;
    way.elapsed += elapsed;
    final share = way.elapsed >= policy.settle
        ? 1.0
        : policy.settleCurve.transform(
            way.elapsed.inMicroseconds / policy.settle.inMicroseconds,
          );
    if (share == 1) {
      _zoom = way.zoom;
      _center = way.center;
      _return = null;
      _updateNeedsFrames();
    } else {
      _zoom = way.fromZoom + (way.zoom - way.fromZoom) * share;
      _center = Offset.lerp(way.fromCenter, way.center, share)!;
    }
    _publish();
  }

  /// Releases the canvas. The [tool] is its owner's, and is not told: set it
  /// to null first when it lives on.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _unlisten();
    if (_tool case final tool? when _drives(tool)) _drivers[tool] = null;
    _view.dispose();
    _placement.dispose();
    _needsFrames.dispose();
  }

  // --- Pointers ---------------------------------------------------------------

  /// A pointer came down; [pans] for a button that always moves the picture.
  /// Returns whether the canvas or its tool has a use for it; otherwise it is
  /// the host's, a page's swipe or a tap, until a second one joins it.
  ///
  /// Nothing is taken while the picture comes back inside its limits.
  bool pointerDown(CanvasPointer pointer, {bool pans = false}) {
    _endPinch();
    if (_view.value == null || _return != null) return false;
    if (!pointer.position.isFinite) return false;
    final CanvasPointer(:id, :position) = pointer;
    if (_grip == null && !pans && (_tool?.pointerDown(pointer) ?? false)) {
      _toolPointers[id] = position;
      return true;
    }
    if (_toolPlacesPicture || pointer.isSecondary) return false;
    // A third finger: held back from the host, and of no use.
    if (_grip != null && _ownPointers.length != 1) return true;
    _ownPointers
      ..addAll(_toolPointers)
      ..[id] = position;
    _cancelToolPointers();
    // One finger has nowhere to go in a picture seen whole.
    if (_ownPointers.length == 1 && !pans && _zoom <= 1) return false;
    _hold(_focus, _span);
    return true;
  }

  /// A pointer that is down moved.
  void pointerMove(CanvasPointer pointer) {
    final CanvasPointer(:id, :position) = pointer;
    if (!position.isFinite) return;
    if (_toolPointers.containsKey(id)) {
      _toolPointers[id] = position;
      _tool!.pointerMove(pointer);
    } else if (_ownPointers.containsKey(id)) {
      _ownPointers[id] = position;
      if (_grip case final grip?) _moveTo(grip, _focus, _span);
    }
  }

  /// A pointer that was down went up.
  void pointerUp(CanvasPointer pointer) {
    if (_toolPointers.remove(pointer.id) != null) {
      _tool!.pointerUp(pointer);
    } else {
      _lift(pointer.id);
    }
  }

  /// A pointer that was down was taken away.
  void pointerCancel(int pointer) {
    if (_toolPointers.remove(pointer) != null) {
      _tool!.pointerCancel(pointer);
    } else {
      _lift(pointer);
    }
  }

  /// A mouse or a pen is over the canvas without touching it, or left it
  /// (null). Returns the cursor to show.
  MouseCursor hover(CanvasPointer? pointer) =>
      _tool?.hover(pointer) ?? MouseCursor.defer;

  /// A trackpad gesture began at [focus]. Returns whether it is taken.
  bool startTransform(Offset focus) {
    _endPinch();
    if (_view.value == null || _return != null || _grip != null) return false;
    if (_toolPointers.isNotEmpty || !focus.isFinite) return false;
    if (_tool?.startTransform(focus) ?? false) return _toolTransforms = true;
    if (_toolPlacesPicture) return false;
    _hold(focus, 1);
    return true;
  }

  /// The trackpad gesture is at [pan], [scale] and [rotation], all since its
  /// start.
  void updateTransform({
    Offset pan = Offset.zero,
    double scale = 1,
    double rotation = 0,
  }) {
    if (_toolTransforms) {
      _tool!.updateTransform(pan: pan, scale: scale, rotation: rotation);
    } else if (_grip case final grip? when _ownPointers.isEmpty) {
      if (!pan.isFinite || !scale.isFinite || scale <= 0) return;
      _moveTo(grip, grip.start + pan, scale);
    }
  }

  /// The trackpad gesture ended.
  void endTransform() {
    _pinch = null;
    if (_toolTransforms) {
      _toolTransforms = false;
      _tool!.endTransform();
    } else if (_ownPointers.isEmpty) {
      _letGo();
    }
  }

  /// One share of a pinch about [focus]: [scale] times as large as before it.
  /// A browser tells a trackpad's pinch so, and never its end: it is over once
  /// nothing more comes for a moment. Returns whether it is taken.
  bool scaleBy(Offset focus, double scale) {
    if (!scale.isFinite || scale <= 0) return false;
    if (_pinch == null) {
      if (!startTransform(focus)) return false;
      _pinch = _Pinch();
      _updateNeedsFrames();
    }
    final pinch = _pinch!
      ..rested = Duration.zero
      ..scale *= scale;
    updateTransform(scale: pinch.scale);
    return true;
  }

  void _endPinch() {
    if (_pinch == null) return;
    endTransform();
    _updateNeedsFrames();
  }

  /// A scroll by [delta] at [position]: up zooms in about it, down zooms out.
  /// Returns whether it is taken.
  bool scroll(Offset position, Offset delta) {
    final view = _view.value;
    if (view == null || _return != null || _grip != null) return false;
    if (_tool?.scroll(position, delta) ?? false) return true;
    // Not under a finger that draws.
    if (_toolPointers.isNotEmpty) return false;
    if (_toolPlacesPicture || policy.scrollStep == 1) return false;
    if (!position.isFinite || !delta.dy.isFinite || delta.dy == 0) return false;
    final notches = (-delta.dy / _notch).clamp(-1, 1);
    final held = _atArea(view, position);
    _zoom = _limited(_zoom * math.pow(policy.scrollStep, notches));
    final center = _centerFor(view.area, held, position, _zoom);
    _center = _inside(view.area, center, _zoom);
    _publish();
    return true;
  }

  // --- Whose gesture it is ----------------------------------------------------

  bool get _toolPlacesPicture => _tool?.placement != null;

  void _cancelToolPointers() {
    if (_toolPointers.isEmpty) return;
    final held = [..._toolPointers.keys];
    _toolPointers.clear();
    held.forEach(_tool!.pointerCancel);
  }

  void _lift(int pointer) {
    if (_ownPointers.remove(pointer) == null || _grip == null) return;
    if (_ownPointers.isEmpty) {
      _letGo();
    } else {
      _hold(_focus, _span);
    }
  }

  Offset get _focus {
    final [first, ...others] = [..._ownPointers.values];
    return others.isEmpty ? first : Offset.lerp(first, others.first, 0.5)!;
  }

  // Two fingers on one spot have no span to compare with.
  double get _span {
    final [first, ...others] = [..._ownPointers.values];
    return others.isEmpty ? 1 : math.max(1, (first - others.first).distance);
  }

  // --- Moving the picture -----------------------------------------------------

  // `_center` is where the fingers ask the picture to be; what is shown past
  // an edge is `_pulled`. So a new grip goes on from the first, and the
  // picture does not jump when a finger comes or goes.
  void _hold(Offset focus, double span) => _grip = _Grip(
    start: focus,
    held: _atArea(_view.value!, focus),
    span: span,
    zoom: _zoom,
  );

  void _moveTo(_Grip grip, Offset focus, double span) {
    // A gesture may leave the limits, but not so far that nothing is left to
    // see or to divide by.
    _zoom = (grip.zoom * span / grip.span).clamp(
      policy.minZoom / 4,
      policy.maxZoom * 4,
    );
    _center = _centerFor(_view.value!.area, grip.held, focus, _zoom);
    grip.focus = focus;
    _publish();
  }

  void _letGo() {
    final grip = _grip;
    if (grip == null) return;
    _grip = null;
    final area = _view.value!.area;
    final zoom = _limited(_zoom);
    final center = _centerFor(area, grip.held, grip.focus, zoom);
    _returnTo(zoom, _inside(area, center, zoom));
    _publish();
  }

  void _returnTo(double zoom, Offset center) {
    final isThere =
        (zoom - _zoom).abs() < 1e-6 && (center - _center).distance < 1e-3;
    if (isThere || reducesMotion || policy.settle == Duration.zero) {
      _zoom = zoom;
      _center = center;
      _return = null;
    } else {
      _return = _Return(
        fromZoom: _zoom,
        fromCenter: _center,
        zoom: zoom,
        center: center,
      );
    }
    _updateNeedsFrames();
  }

  double _limited(double zoom) =>
      zoom.clamp(policy.minZoom, policy.maxZoom).toDouble();

  double _fitIn(Rect area) => math.min(
    area.width / _frame.size.width,
    area.height / _frame.size.height,
  );

  // The place of the result, in its own pixels, the fingers hold at [focus].
  Offset _atArea(CanvasView view, Offset focus) =>
      _center + (focus - view.area.center) / (_fitIn(view.area) * _zoom);

  // The centre that brings [held] under [focus].
  Offset _centerFor(Rect area, Offset held, Offset focus, double zoom) =>
      held - (focus - area.center) / (_fitIn(area) * zoom);

  // [center] with no gap between an edge of the result and the area's, and
  // in the middle where the result is the smaller one.
  Offset _inside(Rect area, Offset center, double zoom) {
    final size = _frame.size;
    final half = area.size / (_fitIn(area) * zoom * 2);
    double along(double at, double reach, double length) => reach * 2 >= length
        ? length / 2
        : at.clamp(reach, length - reach).toDouble();
    return Offset(
      along(center.dx, half.width, size.width),
      along(center.dy, half.height, size.height),
    );
  }

  Offset _pulled(Rect area) {
    final inside = _inside(area, _center, _zoom);
    return inside + (_center - inside) * policy.overpull;
  }

  // --- Telling ----------------------------------------------------------------

  void _publish() {
    final size = _size;
    final view = size == null ? null : viewOn(size, padding: _padding);
    if (view == _view.value) return;
    if (view == null) {
      _toolPointers.clear();
      _toolTransforms = false;
      _pinch = null;
      _ownPointers.clear();
      _grip = null;
      if (_return case final way?) {
        _zoom = way.zoom;
        _center = way.center;
      }
      _return = null;
      _updateNeedsFrames();
    }
    _view.value = view;
    if (_tool case final tool? when _drives(tool)) tool.viewChanged(view);
  }

  void _updatePlacement() => _placement.value = _tool?.placement?.value;

  void _updateNeedsFrames() => _needsFrames.value =
      _return != null || _pinch != null || (_tool?.needsFrames?.value ?? false);
}

/// The hold of one or two fingers, or of a trackpad, on the picture.
final class _Grip {
  _Grip({
    required this.start,
    required this.held,
    required this.span,
    required this.zoom,
  }) : focus = start;

  final Offset start;

  /// What was under [start], in the result's own pixels.
  final Offset held;
  final double span;
  final double zoom;

  /// Where the hold is now.
  Offset focus;
}

/// A pinch that comes in shares.
final class _Pinch {
  /// All of them so far.
  double scale = 1;

  /// How long none has come.
  Duration rested = Duration.zero;
}

/// The way back inside the limits.
final class _Return {
  _Return({
    required this.fromZoom,
    required this.fromCenter,
    required this.zoom,
    required this.center,
  });

  final double fromZoom;
  final Offset fromCenter;
  final double zoom;
  final Offset center;
  Duration elapsed = Duration.zero;
}

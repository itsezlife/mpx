import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/canvas/canvas.dart';
import 'package:mpx_editor/src/paint/paint_policy.dart';
import 'package:mpx_editor/src/paint/paint_shape_edit.dart';
import 'package:mpx_editor/src/paint/paint_state.dart';
import 'package:mpx_editor/src/paint/paint_tool.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/stroke/stroke.dart';

/// Painting over one picture, without a widget: the brushes and the shapes,
/// and what fingers do with them.
///
/// It takes and gives the recipe's [PaintPart] and knows nothing of the rest
/// of the recipe:
///
/// ```dart
/// final paint = PaintController(source: const MediaDimensions(4000, 3000));
/// paint
///   ..setColor(const EditColor(0xFF0A84FF))
///   ..addShape(PaintShapeKind.arrow);
/// final part = paint.value.paint;
/// ```
///
/// A canvas adds a screen to it: as a [CanvasTool] it gets pointers from it.
/// Show the [value]'s paint for every change: a stroke in progress is in it,
/// and the render draws only that anew.
///
/// **One finger draws**, and a finger that goes nowhere leaves a dot. A second
/// one ends the stroke without a trace, for the canvas to be zoomed; the
/// brush keeps its size on screen, so zoomed in it draws finer.
///
/// **A new shape is selected**: a finger on it or on its [handles] changes
/// it, two pinch it, and a touch anywhere else lets go of it and does nothing
/// more. An eraser takes shapes as it takes strokes.
///
/// While a gesture runs, commands are dropped, not queued.
final class PaintController
    with CanvasTool
    implements ValueListenable<PaintState> {
  /// Creates the paint over a picture of [source] size, upright, from
  /// [paint] (null for none).
  ///
  /// [policy] is the preset of [environment] when null, and that is this
  /// platform's when null. A policy that was not given goes on following what
  /// the user points with. [tools] is what brushes were set to before; the
  /// ones that are not in it start from [standardTools].
  PaintController({
    required MediaDimensions source,
    PaintPart? paint,
    PaintPolicy? policy,
    PaintBrush brush = PaintBrush.pen,
    Map<PaintBrush, PaintTool> tools = const {},
    bool fillsShapes = false,
    EditEnvironment? environment,
  }) : this._(
         source: source,
         paint: paint,
         policy: policy,
         brush: brush,
         tools: tools,
         fillsShapes: fillsShapes,
         environment: environment ?? _thisPlatform,
       );

  PaintController._({
    required this.source,
    required PaintPart? paint,
    required PaintPolicy? policy,
    required PaintBrush brush,
    required Map<PaintBrush, PaintTool> tools,
    required bool fillsShapes,
    required EditEnvironment environment,
  }) : _policy = policy ?? PaintPolicy.forEnvironment(environment),
       _environment = policy == null ? environment : null,
       _brush = brushes.contains(brush) ? brush : PaintBrush.pen,
       _tools = UnmodifiableMapView({...standardTools, ...tools}),
       _fillsShapes = fillsShapes,
       _items = paint?.items ?? const [] {
    _reported = _published;
    _state = ValueNotifier(_buildState());
  }

  static EditEnvironment get _thisPlatform => EditEnvironment(
    platform: EditPlatform.from(defaultTargetPlatform),
    width: EditWidthClass.narrow,
    input: EditInputClass.forPlatform(defaultTargetPlatform),
  );

  /// The brushes there are, in their order. The blur brush is not among them
  /// until it can be drawn.
  static const List<PaintBrush> brushes = [
    PaintBrush.pen,
    PaintBrush.arrow,
    PaintBrush.marker,
    PaintBrush.neon,
    PaintBrush.eraser,
  ];

  /// What each brush is set to before the user sets anything.
  static final Map<PaintBrush, PaintTool> standardTools = Map.unmodifiable({
    PaintBrush.pen: PaintTool(color: const EditColor(0xFFFF453A), size: 0.2),
    PaintBrush.arrow: PaintTool(color: const EditColor(0xFFFF8A00), size: 0.2),
    PaintBrush.marker: PaintTool(color: const EditColor(0xFFFFD60A), size: 0.5),
    PaintBrush.neon: PaintTool(color: const EditColor(0xFF34C759), size: 0.5),
    PaintBrush.eraser: PaintTool(color: const EditColor(0xFF000000), size: 0.4),
    PaintBrush.blur: PaintTool(color: const EditColor(0xFF000000), size: 0.4),
  });

  /// The picture's size, upright.
  final MediaDimensions source;

  PaintPolicy _policy;
  // What the policy is the preset of; null when it is the host's.
  EditEnvironment? _environment;

  late final ValueNotifier<PaintState> _state;
  final ValueNotifier<Map<PaintHandle, Offset>> _handles = ValueNotifier(
    const {},
  );
  final ObserverList<ValueChanged<PaintEvent>> _listeners = ObserverList();
  final List<PaintEvent> _pending = [];

  PaintBrush _brush;
  UnmodifiableMapView<PaintBrush, PaintTool> _tools;
  bool _fillsShapes;

  // What is painted, the change of a shape in progress included; the stroke
  // in progress lies over it.
  List<PaintItem> _items;
  PaintItem? _stroke;
  // The place of the selected shape in the items.
  int? _selected;
  // The selected shape was just added, and nothing was done to it yet.
  bool _isFresh = false;
  PaintPart? _reported;

  CanvasView? _view;
  final Map<int, Offset> _pointers = {};
  _Gesture? _gesture;

  // --- What it is -------------------------------------------------------------

  @override
  PaintState get value => _state.value;

  /// Where the selected shape can be held, on the canvas; empty without one.
  ValueListenable<Map<PaintHandle, Offset>> get handles => _handles;

  /// How the paint answers. Another policy ends what is going on; one that
  /// was set stays, whatever the user points with.
  PaintPolicy get policy => _policy;
  set policy(PaintPolicy policy) {
    _environment = null;
    _follow(policy);
  }

  void _follow(PaintPolicy policy) {
    if (policy == _policy) return;
    _giveUp();
    _policy = policy;
    _publish();
  }

  /// Whether nothing more can be added.
  bool get isFull => _items.length >= _policy.maxItems;

  @override
  void addListener(VoidCallback listener) => _state.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _state.removeListener(listener);

  /// Calls [listener] for every [PaintEvent], after the [value] it comes with.
  void addEventListener(ValueChanged<PaintEvent> listener) =>
      _listeners.add(listener);

  /// Stops calling [listener].
  void removeEventListener(ValueChanged<PaintEvent> listener) =>
      _listeners.remove(listener);

  /// Releases the controller.
  void dispose() {
    _state.dispose();
    _handles.dispose();
  }

  // --- Commands ---------------------------------------------------------------

  /// Takes [brush] in hand, and lets go of a selected shape. Nothing for one
  /// that is not among [brushes].
  void setBrush(PaintBrush brush) {
    if (_gesture != null || !brushes.contains(brush)) return;
    _brush = brush;
    _select(null);
    _publish();
  }

  /// Sets the colour of the brush in hand, and of the selected shape.
  ///
  /// While the user still chooses, [isDone] is false: it shows, but makes no
  /// step of the history yet.
  void setColor(EditColor color, {bool isDone = true}) {
    if (_gesture != null) return;
    if (_brush.usesColor || _selected != null) {
      _setTool(_ink, _tools[_ink]!.copyWith(color: color));
    }
    _restyle((shape) => PaintShapeEdit.restyle(shape, color: color));
    if (isDone) _report();
    _publish();
  }

  /// Sets the size of the brush in hand, 0 to 1, and the line of the selected
  /// shape; [isDone] as for [setColor].
  void setSize(double size, {bool isDone = true}) {
    if (_gesture != null || !size.isFinite) return;
    final brush = _selected == null ? _brush : _ink;
    _setTool(brush, _tools[brush]!.copyWith(size: size));
    _restyle((shape) => PaintShapeEdit.restyle(shape, thickness: _width(_ink)));
    if (isDone) _report();
    _publish();
  }

  /// Sets whether shapes are filled, the selected one too.
  void setFillsShapes({required bool fills}) {
    if (_gesture != null) return;
    _fillsShapes = fills;
    _restyle((shape) => PaintShapeEdit.restyle(shape, filled: fills));
    _report();
    _publish();
  }

  /// Adds a shape in the middle of what is seen, and selects it.
  ///
  /// It takes the place of one that was added and not touched since: a burst
  /// of taps on a button leaves one shape, and a second choice is not a second
  /// shape.
  void addShape(PaintShapeKind kind) {
    if (_gesture != null) return;
    final replaced = _isFresh ? _selected : null;
    if (replaced == null && isFull) {
      _pending.add(const PaintEvent$Full());
      return _publish();
    }
    final view = _view;
    final (center, side) = view == null
        ? (
            Offset(source.width / 2, source.height / 2),
            math.min(source.width, source.height).toDouble(),
          )
        : (
            view.toSource(_seen(view).center),
            view.result.shortestSide / view.zoom / view.scale,
          );
    final shape = PaintShapeEdit.create(
      kind,
      center: center,
      radius: side / 5,
      angle: view == null ? EditAngle.zero : _upright(view),
      color: _tools[_ink]!.color,
      thickness: _width(_ink),
      filled: _fillsShapes,
    );
    _items = replaced == null
        ? [..._items, shape]
        : ([..._items]..[replaced] = shape);
    _selected = replaced ?? _items.length - 1;
    _isFresh = true;
    _report();
    _publish();
  }

  /// Lets go of the selected shape. It stays, and where the policy does not
  /// let it be taken again it is final.
  void releaseShape() {
    if (_gesture != null) return;
    _select(null);
    _publish();
  }

  /// Takes the selected shape away.
  void removeShape() {
    final selected = _selected;
    if (_gesture != null || selected == null) return;
    _items = [..._items]..removeAt(selected);
    _select(null);
    _report();
    _publish();
  }

  /// Takes everything away, as one step.
  void clear() {
    if (_gesture != null) return;
    _items = const [];
    _select(null);
    _report();
    _publish();
  }

  /// Takes [paint] as it is, from a history or a cancelled tool: at once,
  /// without a step, dropping what is going on. A selected shape stays so
  /// while there still is one in its place.
  void restore(PaintPart? paint) {
    _giveUp();
    _items = paint?.items ?? const [];
    if (_selected case final selected?
        when selected >= _items.length || _items[selected] is! PaintShape) {
      _select(null);
    }
    _isFresh = false;
    _reported = _published;
    _publish();
  }

  // --- The canvas -------------------------------------------------------------

  @override
  void viewChanged(CanvasView? view) {
    // A stroke goes on when only the bars around the picture move.
    if (!listEquals(view?.matrix, _view?.matrix)) _giveUp();
    _view = view;
    _publish();
  }

  @override
  bool pointerDown(CanvasPointer pointer) {
    final view = _view;
    if (view == null || pointer.isSecondary || !pointer.position.isFinite) {
      return false;
    }
    if (_pointers.isNotEmpty) return _joinedBy(pointer, view);
    _pointWith(pointer);
    _pointers[pointer.id] = pointer.position;
    final at = view.toSource(pointer.position);
    if (_selected case final selected?) {
      final handle = _handleAt(pointer.position);
      if (handle == null && !_holds(selected, pointer.position, view)) {
        // The touch that lets go of a shape does nothing else.
        _select(null);
        _gesture = const _Swallowed();
      } else {
        _hold(selected, handle, at);
      }
    } else if (_brush == PaintBrush.eraser && _items.isEmpty) {
      _gesture = const _Swallowed();
    } else {
      _gesture = _Stroke(_sampler(pointer, at, view), width: _width(_brush));
    }
    _publish();
    return true;
  }

  // Another pointer beside the ones held.
  bool _joinedBy(CanvasPointer pointer, CanvasView view) {
    if (_gesture case _Reshape() when _pointers.length == 1) {
      _pointers[pointer.id] = pointer.position;
      _pinch(view);
      _publish();
      return true;
    }
    if (_gesture is _Stroke) {
      _giveUp();
      _publish();
    }
    return false;
  }

  @override
  void pointerMove(CanvasPointer pointer) {
    final view = _view;
    if (view == null ||
        !_pointers.containsKey(pointer.id) ||
        !pointer.position.isFinite) {
      return;
    }
    _pointers[pointer.id] = pointer.position;
    switch (_gesture) {
      case final _Stroke gesture:
        gesture.sampler.add(
          view.toSource(pointer.position),
          time: pointer.time,
          pressure: _pressureOf(pointer),
        );
        if (gesture.sampler.hasMoved) _draw(gesture);
      case final _Reshape gesture:
        _reshape(gesture, view);
      case _Swallowed() || null:
        return;
    }
    _publish();
  }

  @override
  void pointerUp(CanvasPointer pointer) {
    final view = _view;
    if (_pointers.remove(pointer.id) == null || view == null) return;
    switch (_gesture) {
      case final _Stroke gesture:
        _finishStroke(gesture, view);
      case _Reshape(:final index) when _pointers.isNotEmpty:
        // The finger that stays goes on moving the shape.
        _hold(index, null, view.toSource(_pointers.values.single));
      case _Reshape():
        _gesture = null;
        _report();
      case _Swallowed() || null:
        _gesture = null;
    }
    _publish();
  }

  @override
  void pointerCancel(int pointer) {
    if (_pointers.remove(pointer) == null) return;
    _giveUp();
    _publish();
  }

  @override
  MouseCursor hover(CanvasPointer? pointer) {
    final view = _view;
    if (pointer == null || view == null) return MouseCursor.defer;
    _pointWith(pointer);
    if (_selected case final selected?) {
      if (_handleAt(pointer.position) != null) return SystemMouseCursors.grab;
      return _holds(selected, pointer.position, view)
          ? SystemMouseCursors.move
          : MouseCursor.defer;
    }
    return SystemMouseCursors.precise;
  }

  // --- A trackpad pinches a selected shape ------------------------------------

  // Two places as far apart as fingers would be, about the gesture's focus.
  static const Offset _virtualSpan = Offset(50, 0);

  @override
  bool startTransform(Offset focus) {
    final (view, selected) = (_view, _selected);
    if (view == null || selected == null || _gesture != null) return false;
    if (!focus.isFinite || !_holds(selected, focus, view)) return false;
    _gesture = _Reshape(
      index: selected,
      before: _items,
      from: (
        view.toSource(focus - _virtualSpan),
        view.toSource(focus + _virtualSpan),
      ),
      focus: focus,
    );
    _publish();
    return true;
  }

  @override
  void updateTransform({
    Offset pan = Offset.zero,
    double scale = 1,
    double rotation = 0,
  }) {
    final view = _view;
    final gesture = _gesture;
    if (view == null || gesture is! _Reshape || _pointers.isNotEmpty) return;
    final focus = gesture.focus;
    if (focus == null || !pan.isFinite || !scale.isFinite || scale <= 0) {
      return;
    }
    final span = Offset.fromDirection(rotation, _virtualSpan.dx * scale);
    _replace(
      gesture.index,
      PaintShapeEdit.pinch(
        gesture.shape,
        from: gesture.from,
        to: (
          view.toSource(focus + pan - span),
          view.toSource(focus + pan + span),
        ),
      ),
    );
    _publish();
  }

  @override
  void endTransform() {
    if (_gesture is! _Reshape || _pointers.isNotEmpty) return;
    _gesture = null;
    _report();
    _publish();
  }

  // --- Strokes ----------------------------------------------------------------

  StrokeSampler _sampler(CanvasPointer pointer, Offset at, CanvasView view) =>
      StrokeSampler(
        start: at,
        scale: view.scale,
        step: math.min(_policy.step, _width(_brush) * view.scale),
        dynamics: _policy.dynamicBrushes.contains(_brush)
            ? _policy.dynamics
            : null,
        time: pointer.time,
        pressure: _pressureOf(pointer),
      );

  // A finger's pressure is its area, or a constant: only a pen's means
  // something.
  static double? _pressureOf(CanvasPointer pointer) => switch (pointer.kind) {
    PointerDeviceKind.stylus ||
    PointerDeviceKind.invertedStylus => pointer.pressure,
    _ => null,
  };

  void _draw(_Stroke gesture) {
    if (isFull) {
      _stroke = null;
      _gesture = const _Swallowed();
      _pending.add(const PaintEvent$Full());
      return;
    }
    _stroke = PaintItem.stroke(
      brush: _brush,
      color: _tools[_brush]!.color,
      size: gesture.width,
      path: gesture.sampler.path,
    );
  }

  void _finishStroke(_Stroke gesture, CanvasView view) {
    _gesture = null;
    if (!gesture.sampler.hasMoved && _policy.reshapes) {
      final start = gesture.sampler.path.points.single;
      final tapped = _shapeAt(Offset(start.x, start.y), view);
      if (tapped != null) return _select(tapped);
    }
    _draw(gesture);
    _gesture = null;
    final stroke = _stroke;
    if (stroke == null) return;
    _stroke = null;
    _items = [..._items, stroke];
    _report();
  }

  // --- Shapes -----------------------------------------------------------------

  // The brush a shape takes its colour and line from.
  PaintBrush get _ink => _brush.usesColor ? _brush : PaintBrush.pen;

  void _select(int? index) {
    _selected = index;
    _isFresh = false;
  }

  void _restyle(PaintShape Function(PaintShape shape) change) {
    if (_selected case final selected?) {
      _replace(selected, change(_items[selected] as PaintShape));
      _isFresh = false;
    }
  }

  void _replace(int index, PaintShape shape) {
    if (shape != _items[index]) _items = [..._items]..[index] = shape;
  }

  void _hold(int index, PaintHandle? handle, Offset at) {
    final before = switch (_gesture) {
      _Reshape(:final before) => before,
      _ => _items,
    };
    final shape = _items[index] as PaintShape;
    final anchor = handle == null ? at : PaintShapeEdit.handles(shape)[handle]!;
    _isFresh = false;
    _gesture = _Reshape(
      index: index,
      before: before,
      current: shape,
      handle: handle,
      from: (at, anchor),
    );
  }

  void _pinch(CanvasView view) {
    final gesture = _gesture! as _Reshape;
    final [first, second] = [..._pointers.values];
    _gesture = _Reshape(
      index: gesture.index,
      before: gesture.before,
      current: _items[gesture.index] as PaintShape,
      from: (view.toSource(first), view.toSource(second)),
      isPinch: true,
    );
  }

  void _reshape(_Reshape gesture, CanvasView view) {
    final (from, anchor) = gesture.from;
    final to = view.toSource(_pointers.values.first);
    _replace(gesture.index, switch (gesture.handle) {
      _ when gesture.isPinch => PaintShapeEdit.pinch(
        gesture.shape,
        from: gesture.from,
        to: (to, view.toSource(_pointers.values.last)),
      ),
      null => PaintShapeEdit.move(gesture.shape, to - from),
      // Held beside its middle, a handle does not jump under the finger.
      final handle => PaintShapeEdit.drag(
        gesture.shape,
        handle,
        anchor + to - from,
      ),
    });
  }

  PaintHandle? _handleAt(Offset position) {
    PaintHandle? result;
    var nearest = _policy.handleReach;
    for (final MapEntry(key: handle, value: place) in _handles.value.entries) {
      final distance = (place - position).distance;
      if (distance >= nearest) continue;
      nearest = distance;
      result = handle;
    }
    return result;
  }

  bool _holds(int index, Offset position, CanvasView view) =>
      PaintShapeEdit.distance(
            _items[index] as PaintShape,
            view.toSource(position),
          ) *
          view.scale <=
      _policy.shapeReach;

  // The topmost shape under a tap.
  int? _shapeAt(Offset point, CanvasView view) {
    for (var index = _items.length - 1; index >= 0; index--) {
      if (_items[index] case final PaintShape shape
          when PaintShapeEdit.distance(shape, point) * view.scale <=
              _policy.tapReach) {
        return index;
      }
    }
    return null;
  }

  // The part of the result nothing covers. A result dragged wholly out of the
  // area is still the place to add to.
  static Rect _seen(CanvasView view) => view.result.overlaps(view.area)
      ? view.result.intersect(view.area)
      : view.result;

  // The turn in the picture that looks upright on the canvas.
  static EditAngle _upright(CanvasView view) {
    final up = view.toSource(const Offset(0, -1)) - view.toSource(Offset.zero);
    return EditAngle.radians(up.direction + math.pi / 2);
  }

  // --- Inside -----------------------------------------------------------------

  // Another input class has other reaches. Not in the middle of a gesture:
  // another policy would end it.
  void _pointWith(CanvasPointer pointer) {
    final environment = _environment;
    final input = EditInputClass.fromKind(pointer.kind);
    if (environment == null || input == null || _gesture != null) return;
    if (input == environment.input) return;
    final next = EditEnvironment(
      platform: environment.platform,
      width: environment.width,
      input: input,
    );
    _environment = next;
    _follow(PaintPolicy.forEnvironment(next));
  }

  void _setTool(PaintBrush brush, PaintTool tool) =>
      _tools = UnmodifiableMapView({..._tools, brush: tool});

  // The width of a brush in source pixels.
  double _width(PaintBrush brush) {
    final view = _view;
    final result = view == null
        ? Size(source.width.toDouble(), source.height.toDouble())
        : view.result.size / view.zoom;
    return _policy.sizesOf(brush).at(_tools[brush]!.size, result) /
        (view?.scale ?? 1);
  }

  // Ends the gesture as if it had not been.
  void _giveUp() {
    if (_gesture case _Reshape(:final before)) _items = before;
    _stroke = null;
    _gesture = null;
    _pointers.clear();
  }

  PaintPart? get _published {
    if (_items.isEmpty && _stroke == null) return null;
    final part = PaintPart([..._items, ?_stroke]);
    return part.isIdentity ? null : part;
  }

  void _report() {
    final paint = _published;
    if (paint == _reported) return;
    _reported = paint;
    _pending.add(PaintEvent$Step(paint));
  }

  PaintState _buildState() => PaintState(
    paint: _published,
    phase: switch (_gesture) {
      _Stroke() => const PaintPhase$Drawing(),
      _Reshape(:final handle) => PaintPhase$Reshaping(handle),
      _Swallowed() || null => const PaintPhase$Idle(),
    },
    brush: _brush,
    tools: _tools,
    fillsShapes: _fillsShapes,
    shape: switch (_selected) {
      null => null,
      final selected => _items[selected] as PaintShape,
    },
  );

  void _publish() {
    final (view, state) = (_view, _buildState());
    final handles = switch (state.shape) {
      final shape? when view != null => {
        for (final MapEntry(key: handle, value: place)
            in PaintShapeEdit.handles(shape).entries)
          handle: view.toCanvas(place),
      },
      _ => const <PaintHandle, Offset>{},
    };
    if (!mapEquals(handles, _handles.value)) _handles.value = handles;
    _state.value = state;
    if (_pending.isEmpty) return;
    final events = [..._pending];
    _pending.clear();
    for (final event in events) {
      for (final listener in [..._listeners]) {
        listener(event);
      }
    }
  }
}

/// What the pointers that are down do.
sealed class _Gesture {
  const _Gesture();
}

final class _Stroke extends _Gesture {
  const _Stroke(this.sampler, {required this.width});

  final StrokeSampler sampler;

  /// Of the line, in source pixels.
  final double width;
}

final class _Reshape extends _Gesture {
  _Reshape({
    required this.index,
    required this.before,
    required this.from,
    PaintShape? current,
    this.handle,
    this.isPinch = false,
    this.focus,
  }) : shape = current ?? before[index] as PaintShape;

  /// The place of the shape in the items.
  final int index;

  /// The items before the first finger, to go back to.
  final List<PaintItem> before;

  /// The shape when this part of the gesture began.
  final PaintShape shape;

  /// The held handle; null for the whole shape.
  final PaintHandle? handle;

  /// Whether two fingers hold it.
  final bool isPinch;

  /// The two fingers of a pinch; else the finger, and the place it holds.
  final (Offset, Offset) from;

  /// Where a trackpad's gesture began on the canvas.
  final Offset? focus;
}

/// A pointer that does nothing until it is up.
final class _Swallowed extends _Gesture {
  const _Swallowed();
}

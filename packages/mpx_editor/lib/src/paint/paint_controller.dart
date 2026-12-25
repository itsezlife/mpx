import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/canvas/canvas.dart';
import 'package:mpx_editor/src/paint/paint_gestures.dart';
import 'package:mpx_editor/src/paint/paint_item_drawing.dart';
import 'package:mpx_editor/src/paint/paint_policy.dart';
import 'package:mpx_editor/src/paint/paint_settings.dart';
import 'package:mpx_editor/src/paint/paint_settings_codec.dart';
import 'package:mpx_editor/src/paint/paint_shape_edit.dart';
import 'package:mpx_editor/src/paint/paint_shape_sight.dart';
import 'package:mpx_editor/src/paint/paint_shape_snap.dart';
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
/// more. An eraser takes shapes as it takes strokes. Where the policy says so
/// ([PaintPolicy.drawsShapes]) a shape that is chosen is drawn instead of put
/// in the middle: see [chooseShape].
///
/// What else a hand can do is the policy's: rest to paint over everything, or
/// to turn a stroke into a shape, or hold Shift for a straight line. Some of
/// it, and an arrow's head, comes to its end by itself
/// ([PaintPhase$Finishing]); the canvas lets the time pass.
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
  /// the user points with.
  ///
  /// [kind] is what the picture is of; it says which [brushes] there are.
  /// [brush], [tools] and [fillsShapes] are what the host wants to start with.
  /// What it does not say is as it was the last time, by what [memory] holds,
  /// or else as in [standardTools], with the pen in hand.
  PaintController({
    required MediaDimensions source,
    PaintPart? paint,
    PaintPolicy? policy,
    EditSourceKind kind = EditSourceKind.photo,
    PaintBrush? brush,
    Map<PaintBrush, PaintTool> tools = const {},
    bool? fillsShapes,
    EditorMemory? memory,
    EditEnvironment? environment,
  }) : this._(
         source: source,
         paint: paint,
         policy: policy,
         brushes: brushesFor(kind),
         brush: brush,
         tools: tools,
         fillsShapes: fillsShapes,
         memory: memory,
         environment: environment ?? EditEnvironment.forPlatform(),
       );

  PaintController._({
    required this.source,
    required PaintPart? paint,
    required PaintPolicy? policy,
    required this.brushes,
    required PaintBrush? brush,
    required Map<PaintBrush, PaintTool> tools,
    required bool? fillsShapes,
    required this.memory,
    required EditEnvironment environment,
  }) : _policy = policy ?? PaintPolicy.forEnvironment(environment),
       _environment = policy == null ? environment : null,
       _brush = brushes.contains(brush) ? brush! : PaintBrush.pen,
       _tools = UnmodifiableMapView({...standardTools, ...tools}),
       _fillsShapes = fillsShapes ?? false,
       _items = paint?.items ?? const [] {
    _reported = _published;
    _state = ValueNotifier(_buildState());
    if (memory != null) {
      unawaited(_recall(brush: brush, tools: tools, fillsShapes: fillsShapes));
    }
  }

  /// The brushes for a picture of [kind], in their order. The blur brush is
  /// for photos only: over moving frames it would have to blur each of them.
  static List<PaintBrush> brushesFor(EditSourceKind kind) => [
    PaintBrush.pen,
    PaintBrush.arrow,
    PaintBrush.marker,
    PaintBrush.neon,
    PaintBrush.eraser,
    if (kind == EditSourceKind.photo) PaintBrush.blur,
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

  /// The brushes there are, in their order.
  final List<PaintBrush> brushes;

  /// Where the brushes' settings are remembered; null for nowhere.
  final EditorMemory? memory;

  // Under it `PaintSettingsCodec` keeps them.
  static const String _memoryKey = 'paint.tools';

  PaintPolicy _policy;
  // What the policy is the preset of; null when it is the host's.
  EditEnvironment? _environment;

  late final ValueNotifier<PaintState> _state;
  final ValueNotifier<Map<PaintHandle, Offset>> _handles = ValueNotifier(
    const {},
  );
  final ObserverList<ValueChanged<PaintEvent>> _listeners = ObserverList();
  final List<PaintEvent> _pending = [];
  final ValueNotifier<List<PaintGuideLine>> _guides = ValueNotifier(const []);
  final ValueNotifier<bool> _needsFrames = ValueNotifier(false);
  final ValueNotifier<Rect?> _brushMark = ValueNotifier(null);
  bool _isDisposed = false;
  // The user set something: what is remembered comes too late.
  bool _isSet = false;

  PaintBrush _brush;
  UnmodifiableMapView<PaintBrush, PaintTool> _tools;
  bool _fillsShapes;

  // What is painted, the change of a shape in progress included; what is being
  // drawn lies over it.
  List<PaintItem> _items;
  List<PaintItem> _live = const [];
  // The place of the selected shape in the items.
  int? _selected;
  // The selected shape was just added, and nothing was done to it yet.
  bool _isFresh = false;
  // What the next touch draws.
  PaintShapeKind? _armed;
  PaintPart? _reported;

  CanvasView? _view;
  final Map<int, Offset> _pointers = {};
  _Gesture? _gesture;
  // Where the mouse is; null for a finger, which covers what it is on.
  Offset? _mouse;

  // --- What it is -------------------------------------------------------------

  @override
  PaintState get value => _state.value;

  /// Where the selected shape can be held, on the canvas; empty without one.
  ValueListenable<Map<PaintHandle, Offset>> get handles => _handles;

  /// The lines that show what holds the selected shape while it is moved;
  /// empty when nothing does.
  ValueListenable<List<PaintGuideLine>> get guides => _guides;

  /// The dot a click would leave where the mouse is, on the canvas: how large
  /// the brush is. Null without a mouse over the canvas, and while a shape is
  /// what is worked on.
  ValueListenable<Rect?> get brushMark => _brushMark;

  /// How the paint answers. Another policy ends what is going on; one that
  /// was set stays, whatever the user points with.
  PaintPolicy get policy => _policy;
  set policy(PaintPolicy policy) {
    _environment = null;
    _follow(policy);
  }

  void _follow(PaintPolicy policy) {
    if (policy == _policy) return;
    _endNow();
    _policy = policy;
    if (!policy.drawsShapes) _armed = null;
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
    _isDisposed = true;
    _state.dispose();
    _handles.dispose();
    _guides.dispose();
    _brushMark.dispose();
    _needsFrames.dispose();
  }

  // --- Commands ---------------------------------------------------------------

  // Whether nothing is under a finger. What only has to finish is there at
  // once: the user has gone on.
  bool _isFree() {
    if (_gesture case _Finish(:final item) when _pointers.isEmpty) {
      _commit(item);
    }
    return _gesture == null;
  }

  /// Takes [brush] in hand, and lets go of a shape, selected or chosen.
  /// Nothing for one that is not among [brushes].
  void setBrush(PaintBrush brush) {
    if (!_isFree() || !brushes.contains(brush)) return;
    _brush = brush;
    _armed = null;
    _select(null);
    _remember();
    _publish();
  }

  /// Sets the colour of the brush in hand, and of the selected shape.
  ///
  /// While the user still chooses, [isDone] is false: it shows, but makes no
  /// step of the history yet.
  void setColor(EditColor color, {bool isDone = true}) {
    if (!_isFree()) return;
    if (_brush.usesColor || _selected != null) {
      _setTool(_ink, _tools[_ink]!.copyWith(color: color));
    }
    _restyle((shape) => PaintShapeEdit.restyle(shape, color: color));
    _isSet = true;
    if (isDone) {
      _report();
      _remember();
    }
    _publish();
  }

  /// Sets the size of the brush in hand, 0 to 1, and the line of the selected
  /// shape; [isDone] as for [setColor].
  void setSize(double size, {bool isDone = true}) {
    if (!_isFree() || !size.isFinite) return;
    final brush = _selected == null ? _brush : _ink;
    _setTool(brush, _tools[brush]!.copyWith(size: size));
    _restyle((shape) => PaintShapeEdit.restyle(shape, thickness: _width(_ink)));
    _isSet = true;
    if (isDone) {
      _report();
      _remember();
    }
    _publish();
  }

  /// Sets whether shapes are filled, the selected one too.
  void setFillsShapes({required bool fills}) {
    if (!_isFree()) return;
    _fillsShapes = fills;
    _restyle((shape) => PaintShapeEdit.restyle(shape, filled: fills));
    _report();
    _remember();
    _publish();
  }

  /// The user chose a shape. Where the policy draws shapes, the next touch
  /// does: from corner to corner, an arrow from its start to its tip, or as
  /// large as usual where a click is; until then the shape is
  /// [PaintState.armed]. Elsewhere, and with [atOnce], it is [addShape].
  void chooseShape(PaintShapeKind kind, {bool atOnce = false}) {
    if (!_isFree()) return;
    if (atOnce || !_policy.drawsShapes) {
      _armed = null;
      return addShape(kind);
    }
    _select(null);
    _armed = kind;
    _publish();
  }

  /// Takes back the choice of a shape to draw. Returns whether there was one,
  /// so that a key that goes a step back knows whether it did.
  bool disarmShape() {
    if (!_isFree() || _armed == null) return false;
    _armed = null;
    _publish();
    return true;
  }

  /// Adds a shape in the middle of what is seen, and selects it.
  ///
  /// It takes the place of one that was added and not touched since: a burst
  /// of taps on a button leaves one shape, and a second choice is not a second
  /// shape.
  void addShape(PaintShapeKind kind) {
    if (!_isFree()) return;
    final replaced = _isFresh ? _selected : null;
    if (replaced == null && isFull) {
      _pending.add(const PaintEvent$Full());
      return _publish();
    }
    final view = _view;
    final center = view == null
        ? Offset(source.width / 2, source.height / 2)
        : view.toSource(_seen(view).center);
    final shape = _createShape(kind, center: center);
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
    if (!_isFree()) return;
    // A colour or a size that was only tried is seen, so it counts.
    _report();
    _select(null);
    _publish();
  }

  // As large as usual.
  PaintShape _createShape(PaintShapeKind kind, {required Offset center}) {
    final view = _view;
    final side = view == null
        ? math.min(source.width, source.height).toDouble()
        : view.result.shortestSide / view.zoom / view.scale;
    return PaintShapeEdit.create(
      kind,
      center: center,
      radii: Size.square(side / 5),
      angle: view == null ? EditAngle.zero : PaintShapeSight.upright(view),
      color: _tools[_ink]!.color,
      thickness: _width(_ink),
      filled: _fillsShapes,
    );
  }

  /// Puts a copy of the selected shape on top, beside it, and selects that;
  /// nothing where the policy has no copies.
  void duplicateShape() {
    final (selected, duplicate) = (_selected, _policy.duplicate);
    if (!_isFree() || selected == null || duplicate == null) return;
    if (isFull) {
      _pending.add(const PaintEvent$Full());
      return _publish();
    }
    final shape = _items[selected] as PaintShape;
    final view = _view;
    final by = switch (duplicate.unit) {
      PaintDuplicateUnit.result => Size.square(
        view?.result.width ?? source.width.toDouble(),
      ),
      PaintDuplicateUnit.shape => PaintShapeSight.boundsOf(shape, view).size,
    };
    final offset = Offset(by.width, by.height) * duplicate.share;
    _items = [
      ..._items,
      PaintShapeEdit.move(
        shape,
        view == null
            ? offset
            : view.toSource(offset) - view.toSource(Offset.zero),
      ),
    ];
    _select(_items.length - 1);
    _report();
    _publish();
  }

  /// Takes the selected shape away.
  void removeShape() {
    final selected = _selected;
    if (!_isFree() || selected == null) return;
    _items = [..._items]..removeAt(selected);
    _select(null);
    _report();
    _publish();
  }

  /// Takes everything away, as one step.
  void clear() {
    if (!_isFree()) return;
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
    _guides.value = const [];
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
    if (view == null) {
      _endNow();
      _mouse = null;
    } else if (!listEquals(view.matrix, _view?.matrix)) {
      _keepNow();
    }
    _view = view;
    _publish();
  }

  @override
  bool pointerDown(CanvasPointer pointer) {
    final view = _view;
    if (view == null || !pointer.position.isFinite) return false;
    if (!_isFree() && _gesture is _Finish) {
      // Under the finger that drew it, and kept from the canvas too: it is over
      // in a moment.
      _pointers[pointer.id] = pointer.position;
      return true;
    }
    if (pointer.isSecondary) {
      if (_pointers.isNotEmpty || _armed == null) return false;
      _pointers[pointer.id] = pointer.position;
      _armed = null;
      _gesture = const _Swallowed();
      _publish();
      return true;
    }
    if (_pointers.isNotEmpty) return _joinedBy(pointer, view);
    _pointWith(pointer);
    _follows(pointer);
    _pointers[pointer.id] = pointer.position;
    final at = view.toSource(pointer.position);
    if (_armed case final kind?) {
      if (isFull) {
        _pending.add(const PaintEvent$Full());
        _gesture = const _Swallowed();
      } else {
        _gesture = _Draft(kind, from: pointer.position);
      }
    } else if (_selected case final selected?) {
      final handle = _handleAt(pointer.position);
      if (handle == null && !_holds(selected, pointer.position, view)) {
        // The touch that lets go of a shape does nothing else.
        _select(null);
        _gesture = const _Swallowed();
      } else {
        _hold(selected, handle, at, time: pointer.time);
      }
    } else if (_brush == PaintBrush.eraser && _items.isEmpty) {
      _gesture = const _Swallowed();
    } else {
      _gesture = _Stroke(
        _sampler(pointer, at, view),
        width: _width(_brush),
        at: pointer.position,
        // A finger that rests on a shape is about the shape.
        canFill:
            _policy.fill != null &&
            !(_policy.reshapes && _shapeAt(at, view) != null),
        canBecomeShape:
            _policy.recognition != null &&
            const {PaintBrush.pen, PaintBrush.marker}.contains(_brush),
      );
    }
    _publish();
    return true;
  }

  // Another pointer beside the ones held.
  bool _joinedBy(CanvasPointer pointer, CanvasView view) {
    if (_gesture case _Reshape() when _pointers.length == 1) {
      _pointers[pointer.id] = pointer.position;
      _pinch(view, pointer.time);
      _publish();
      return true;
    }
    if (_gesture is _Stroke || _gesture is _Draft) {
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
    _follows(pointer);
    switch (_gesture) {
      case final _Stroke gesture:
        _moveStroke(gesture, pointer, view);
      case final _Draft gesture:
        _moveDraft(gesture, pointer, view);
      case final _Reshape gesture:
        _reshape(gesture, view, pointer);
      case _Swallowed() || _Finish() || null:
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
      case final _Draft gesture:
        _finishDraft(gesture, view);
      case _Reshape(:final index) when _pointers.isNotEmpty:
        // The finger that stays goes on moving the shape.
        _settle();
        _hold(
          index,
          null,
          view.toSource(_pointers.values.single),
          time: pointer.time,
        );
      case _Reshape():
        _settle();
        _gesture = null;
        _report();
      case _Finish():
        return;
      case _Swallowed() || null:
        if (_pointers.isEmpty) _gesture = null;
    }
    _publish();
  }

  @override
  void pointerCancel(int pointer) {
    if (_pointers.remove(pointer) == null || _gesture is _Finish) return;
    _giveUp();
    _publish();
  }

  @override
  MouseCursor hover(CanvasPointer? pointer) {
    final view = _view;
    if (pointer != null) _pointWith(pointer);
    _follows(pointer);
    _updateBrushMark();
    if (pointer == null || view == null) return MouseCursor.defer;
    if (_selected case final selected?) {
      if (_handleAt(pointer.position) != null) return SystemMouseCursors.grab;
      return _holds(selected, pointer.position, view)
          ? SystemMouseCursors.move
          : MouseCursor.defer;
    }
    return SystemMouseCursors.precise;
  }

  // --- Time -------------------------------------------------------------------

  @override
  ValueListenable<bool> get needsFrames => _needsFrames;

  @override
  void advance(Duration elapsed) {
    if (elapsed <= Duration.zero) return;
    switch (_gesture) {
      case final _Stroke gesture:
        _rest(gesture, elapsed);
      case final _Finish gesture:
        _goOn(gesture, elapsed);
      case final _Reshape gesture:
        _advanceSnap(gesture, elapsed);
      case _Draft() || _Swallowed() || null:
        return;
    }
    _publish();
  }

  bool get _waits => switch (_gesture) {
    final _Stroke stroke =>
      stroke.canFill ||
          stroke.canBecomeShape && stroke.age <= _policy.recognition!.within ||
          stroke.figure != null,
    _Finish() => true,
    _Reshape(:final snap) => snap != null,
    _Draft() || _Swallowed() || null => false,
  };

  void _goOn(_Finish finish, Duration elapsed) {
    finish.elapsed += elapsed;
    final part =
        finish.elapsed.inMicroseconds /
        math.max(1, finish.motion.duration.inMicroseconds);
    if (finish.haptic case (final at, final haptic)? when part >= at) {
      finish.haptic = null;
      _pending.add(PaintEvent$Haptic(haptic));
    }
    if (part >= 1) return _commit(finish.item);
    _live = finish.frame(finish.motion.at(finish.elapsed));
  }

  // Brings [item] to its end by itself, with [frame] saying what shows on the
  // way, and [haptic] felt at a part of it.
  void _finish(
    PaintItem item,
    PaintMotion motion, {
    required List<PaintItem> Function(double t) frame,
    Duration elapsed = Duration.zero,
    (double, PaintHaptic)? haptic,
  }) {
    final finish = _Finish(item, motion, frame: frame, haptic: haptic);
    _gesture = finish;
    _goOn(finish, elapsed);
  }

  // What was drawn is there.
  void _commit(PaintItem item) {
    _live = const [];
    _items = [..._items, item];
    // A finger that is still down does nothing more.
    _gesture = _pointers.isEmpty ? null : const _Swallowed();
    _report();
  }

  // --- A trackpad pinches a selected shape ------------------------------------

  // Two places as far apart as fingers would be, about the gesture's focus.
  static const Offset _virtualSpan = Offset(50, 0);

  @override
  bool startTransform(Offset focus) {
    final (view, selected) = (_view, _selected);
    // Nor may the canvas zoom under what is finishing.
    if (!_isFree() && _gesture is _Finish) return true;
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
      snap: PaintShapeSnap.start(
        _items[selected] as PaintShape,
        rules: _policy.snapping,
        view: view,
        isPinch: true,
      ),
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
    // A trackpad's gesture has no clock here: it counts as a slow one.
    _snapTo(
      gesture,
      Duration.zero,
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
    _settle();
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

  void _moveStroke(_Stroke stroke, CanvasPointer pointer, CanvasView view) {
    final position = pointer.position;
    if (stroke.canFill) {
      // The finger rests, or the dot grows from under it.
      if ((position - stroke.start).distance > _policy.fill!.reach) {
        stroke
          ..canFill = false
          ..growing = null;
      }
    }
    if (stroke.canBecomeShape &&
        (position - stroke.restsAt).distance > _policy.recognition!.reach) {
      stroke
        ..restsAt = position
        ..resting = Duration.zero
        ..isAsked = false
        ..figure = null
        ..offered = Duration.zero;
    }
    if (_policy.straightens && pointer.isConstrained) {
      final from = view.toCanvas(stroke.sampler.lineStart);
      stroke.sampler.lineTo(
        view.toSource(_straight(from, position)),
        time: pointer.time,
      );
    } else {
      stroke.sampler.add(
        view.toSource(position),
        time: pointer.time,
        pressure: _pressureOf(pointer),
      );
    }
    if (stroke.growing == null && stroke.sampler.hasMoved) _draw(stroke);
  }

  // The nearest place to [to] on a line from [from] at a multiple of 45
  // degrees.
  static Offset _straight(Offset from, Offset to) {
    final way = to - from;
    const step = math.pi / 4;
    final angle = (way.direction / step).round() * step;
    final along = Offset.fromDirection(angle);
    return from + along * (way.dx * along.dx + way.dy * along.dy);
  }

  // Whether there is room for one more; a try without is told and is over.
  bool _hasRoom() {
    if (!isFull) return true;
    _live = const [];
    _gesture = const _Swallowed();
    _pending.add(const PaintEvent$Full());
    return false;
  }

  // The stroke so far. An arrow has no head until it is let go of: it would
  // turn about with every tremble of the hand.
  void _draw(_Stroke gesture) {
    if (!_hasRoom()) return;
    final brush = _brush == PaintBrush.arrow ? PaintBrush.pen : _brush;
    final figure = gesture.figure;
    if (figure == null) {
      _live = [_strokeOf(gesture, brush)];
    } else {
      final shown = _policy.recognition!.offer.at(gesture.offered) / 2;
      _live = [
        _strokeOf(gesture, brush, opacity: 1 - shown),
        _faded(figure, shown),
      ];
    }
  }

  PaintItem$Stroke _strokeOf(
    _Stroke gesture,
    PaintBrush brush, {
    double opacity = 1,
  }) => PaintItem$Stroke(
    brush: brush,
    color: _through(_tools[_brush]!.color, opacity),
    size: gesture.width,
    path: gesture.sampler.path,
  );

  static EditColor _through(EditColor color, double opacity) {
    final alpha = ((color.argb >>> 24) * opacity).round();
    return EditColor(color.argb & 0x00FFFFFF | alpha << 24);
  }

  static PaintShape _faded(PaintShape shape, double opacity) =>
      PaintShapeEdit.restyle(shape, color: _through(shape.color, opacity));

  void _finishStroke(_Stroke gesture, CanvasView view) {
    _gesture = null;
    // Taken back while the dot grew.
    if (gesture.growing != null) {
      _live = const [];
      return;
    }
    if (!gesture.sampler.hasMoved && _policy.reshapes) {
      final start = gesture.sampler.path.points.single;
      final tapped = _shapeAt(Offset(start.x, start.y), view);
      if (tapped != null) return _select(tapped);
    }
    if (!_hasRoom()) {
      _gesture = null;
      return;
    }
    if (gesture.figure case final figure?) {
      return _finishFigure(gesture, figure);
    }
    final stroke = _strokeOf(gesture, _brush);
    final ends = _brush == PaintBrush.arrow
        ? PaintItemDrawing.arrowHeadEnds(stroke)
        : null;
    if (ends == null || _policy.arrowHead.duration == Duration.zero) {
      return _commit(stroke);
    }
    _finish(
      stroke,
      _policy.arrowHead,
      frame: (t) => [_withHead(stroke, ends, t)],
      haptic: (0.4, PaintHaptic.arrowHead),
    );
  }

  // The arrow's line with its head [t] of its length out: as one line that
  // goes to each end and back, so that a see-through colour stays one tone.
  static PaintItem$Stroke _withHead(
    PaintItem$Stroke stroke,
    (Offset, Offset) ends,
    double t,
  ) {
    final points = stroke.path.points;
    final last = points.last;
    final tip = Offset(last.x, last.y);
    // A doubled point is a corner.
    Iterable<StrokePoint> corner(Offset at) => [
      for (var i = 0; i < 2; i++) StrokePoint(at.dx, at.dy, width: last.width),
    ];
    return PaintItem$Stroke(
      brush: PaintBrush.pen,
      color: stroke.color,
      size: stroke.size,
      path: StrokePath([
        ...points,
        last,
        for (final end in [ends.$1, ends.$2]) ...[
          ...corner(Offset.lerp(tip, end, t)!),
          ...corner(tip),
        ],
      ]),
    );
  }

  // --- A finger that rests ----------------------------------------------------

  void _rest(_Stroke stroke, Duration elapsed) {
    stroke
      ..age += elapsed
      ..resting += elapsed;
    if (stroke.canFill) {
      final fill = _policy.fill!;
      if (stroke.age >= fill.hold) _grow(stroke, fill, stroke.age - fill.hold);
      return;
    }
    if (!stroke.canBecomeShape) return;
    final rules = _policy.recognition!;
    if (stroke.figure != null) {
      stroke.offered += elapsed;
      _draw(stroke);
    } else if (!stroke.isAsked &&
        stroke.resting >= rules.pause &&
        stroke.age <= rules.within) {
      stroke.isAsked = true;
      if (stroke.sampler.length < rules.minPoints || isFull) return;
      final figure = _figureOf(stroke);
      if (figure == null) return;
      stroke.figure = figure;
      _pending.add(const PaintEvent$Haptic(PaintHaptic.shapeOffered));
      _draw(stroke);
    }
  }

  // Paints over everything, by a dot that has grown for [growing].
  void _grow(_Stroke stroke, PaintFill fill, Duration growing) {
    if (!_hasRoom()) return;
    final at = stroke.sampler.path.points.first;
    final from = Offset(at.x, at.y);
    var farthest = 0.0;
    for (final x in [0, source.width]) {
      for (final y in [0, source.height]) {
        final corner = Offset(x.toDouble(), y.toDouble());
        farthest = math.max(farthest, (corner - from).distance);
      }
    }
    final color = _tools[_brush]!.color;
    // Room for the round edge to pass the corner.
    final whole = math.max(farthest * 2.02, stroke.width);
    PaintItem dot(double t) => PaintItem.stroke(
      brush: _brush.usesColor ? PaintBrush.pen : _brush,
      color: _brush == PaintBrush.marker
          ? _through(color, fill.markerOpacity)
          : color,
      size: math.max(1, whole * t),
      path: StrokePath([StrokePoint(from.dx, from.dy)]),
    );

    if (growing < fill.confirm) {
      stroke.growing = growing;
      _live = [dot(fill.motion.at(growing))];
      return;
    }
    _pending.add(const PaintEvent$Haptic(PaintHaptic.fill));
    _finish(dot(1), fill.motion, elapsed: growing, frame: (t) => [dot(t)]);
  }

  // The shape a stroke looks like, drawn by the brush in hand.
  PaintShape? _figureOf(_Stroke stroke) {
    final isMarker = _brush == PaintBrush.marker;
    return PaintShapeSight.recognize(
      stroke.sampler.path,
      view: _view!,
      color: _through(
        _tools[_brush]!.color,
        isMarker ? PaintItemDrawing.markerOpacity : 1,
      ),
      size: stroke.width * (isMarker ? PaintItemDrawing.markerWidth : 1),
    );
  }

  void _finishFigure(_Stroke gesture, PaintShape figure) {
    _pending.add(const PaintEvent$Haptic(PaintHaptic.shapeTaken));
    final rules = _policy.recognition!;
    final shown = rules.offer.at(gesture.offered) / 2;
    final brush = _brush;
    _finish(
      figure,
      rules.motion,
      frame: (t) => [
        _strokeOf(gesture, brush, opacity: (1 - shown) * (1 - t)),
        _faded(figure, shown + (1 - shown) * t),
      ],
    );
  }

  // --- Drawing a shape --------------------------------------------------------

  // Smaller than this part of the picture's longer side it is no shape yet.
  static const double _leastShape = 0.05;

  // How far a mouse goes before it draws one, in logical pixels.
  static const double _draftSlop = 4;

  void _moveDraft(_Draft draft, CanvasPointer pointer, CanvasView view) {
    if (pointer.isSecondary) {
      // The other button takes the draft back; the shape stays chosen.
      _live = const [];
      _gesture = const _Swallowed();
      return;
    }
    final from = draft.from;
    var to = pointer.position;
    if (!draft.hasLeft && (to - from).distance < _draftSlop) return;
    draft.hasLeft = true;
    if (pointer.isConstrained) {
      final way = to - from;
      final side = math.max(way.dx.abs(), way.dy.abs());
      to = draft.kind == PaintShapeKind.arrow
          ? _straight(from, to)
          : from + Offset(way.dx < 0 ? -side : side, way.dy < 0 ? -side : side);
    }
    final shape = PaintShapeEdit.createBetween(
      draft.kind,
      from: view.toSource(from),
      to: view.toSource(to),
      angle: PaintShapeSight.upright(view),
      color: _tools[_ink]!.color,
      thickness: _width(_ink),
      filled: _fillsShapes,
    );
    final least =
        math.max(source.width, source.height) * _leastShape * view.scale;
    final size = Rect.fromPoints(from, to).size;
    final fits = draft.kind == PaintShapeKind.arrow
        ? (to - from).distance >= least
        : size.shortestSide >= least;
    draft.shape = fits ? shape : null;
    _live = [if (fits) shape else _faded(shape, 0.5)];
  }

  void _finishDraft(_Draft draft, CanvasView view) {
    _live = const [];
    _gesture = null;
    final shape = draft.hasLeft
        ? draft.shape
        : _createShape(draft.kind, center: view.toSource(draft.from));
    // Too small: nothing was drawn, and the next touch tries again.
    if (shape == null) return;
    _armed = null;
    _commit(shape);
    _select(_items.length - 1);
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

  void _hold(
    int index,
    PaintHandle? handle,
    Offset at, {
    required Duration time,
  }) {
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
      snap: PaintShapeSnap.start(
        shape,
        rules: _policy.snapping,
        view: _view,
        handle: handle,
        time: time,
      ),
    );
  }

  void _pinch(CanvasView view, Duration time) {
    final gesture = _gesture! as _Reshape;
    final [first, second] = [..._pointers.values];
    final shape = _items[gesture.index] as PaintShape;
    _gesture = _Reshape(
      index: gesture.index,
      before: gesture.before,
      current: shape,
      from: (view.toSource(first), view.toSource(second)),
      isPinch: true,
      snap: PaintShapeSnap.start(
        shape,
        rules: _policy.snapping,
        view: _view,
        isPinch: true,
        time: time,
      ),
    );
  }

  void _reshape(_Reshape gesture, CanvasView view, CanvasPointer pointer) {
    final (from, anchor) = gesture.from;
    final to = view.toSource(_pointers.values.first);
    _snapTo(gesture, pointer.time, switch (gesture.handle) {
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
        pointer.isConstrained
            ? _steady(gesture, handle, anchor + to - from, view)
            : anchor + to - from,
        keepsShape: _policy.keepsShape && !pointer.isStretching,
      ),
    });
  }

  // Where [handle] goes instead of [to] while Shift is held: to the nearest of
  // the policy's angles around what stays, as they are seen.
  Offset _steady(
    _Reshape gesture,
    PaintHandle handle,
    Offset to,
    CanvasView view,
  ) {
    final shape = gesture.shape;
    final degrees = _policy.handleStep;
    if (degrees == null) return to;
    final box = PaintShapeEdit.boxOf(shape);
    final Offset about;
    // The way to the handle of a shape that is upright, and how far it is.
    var upright = 0.0;
    double? length;
    switch ((handle, shape)) {
      case (PaintHandle.tail, PaintShape$Arrow(:final tip)):
        about = view.toCanvas(Offset(tip.x, tip.y));
      case (PaintHandle.tip, PaintShape$Arrow(:final tail)):
        about = view.toCanvas(Offset(tail.x, tail.y));
      case (PaintHandle.turn || PaintHandle.point, _) when box != null:
        about = view.toCanvas(Offset(box.center.x, box.center.y));
        Offset wayIn(PaintShape shape) =>
            switch (PaintShapeEdit.handles(shape)[handle]) {
              final at? => view.toCanvas(at) - about,
              null => Offset.zero,
            };
        upright = wayIn(
          PaintShapeEdit.turn(
            shape,
            PaintShapeSight.upright(view).radians - box.angle.radians,
            withTail: false,
          ),
        ).direction;
        length = wayIn(_items[gesture.index] as PaintShape).distance;
      case _:
        return to;
    }
    final way = view.toCanvas(to) - about;
    final step = degrees * math.pi / 180;
    final angle = ((way.direction - upright) / step).round() * step + upright;
    return view.toSource(
      about + Offset.fromDirection(angle, length ?? way.distance),
    );
  }

  // The fingers ask for [free]; the shape goes where it is caught.
  void _snapTo(_Reshape gesture, Duration time, PaintShape free) {
    final snap = gesture.snap;
    if (snap == null) return _replace(gesture.index, free);
    if (snap.moveTo(free, time)) _feelSnap();
    _applySnap(gesture, snap);
  }

  void _advanceSnap(_Reshape gesture, Duration elapsed) {
    final snap = gesture.snap;
    if (snap == null) return;
    if (snap.advance(elapsed)) _feelSnap();
    _applySnap(gesture, snap);
  }

  void _feelSnap() => _pending.add(const PaintEvent$Haptic(PaintHaptic.snap));

  void _applySnap(_Reshape gesture, PaintShapeSnap snap) {
    _replace(gesture.index, snap.shape);
    _guides.value = snap.guides;
  }

  // Puts a shape on its way to where it was caught there.
  void _settle() {
    if (_gesture case _Reshape(:final index, :final snap?)) {
      _replace(index, snap.end);
    }
    _guides.value = const [];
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

  // --- Memory -----------------------------------------------------------------

  static const String _remembered = 'brushes';

  Future<void> _recall({
    required PaintBrush? brush,
    required Map<PaintBrush, PaintTool> tools,
    required bool? fillsShapes,
  }) => EditOp.memoryFailed.guard(what: _remembered, () async {
    final kept = await memory!.read(_memoryKey);
    if (kept == null || _isDisposed || _isSet) return;
    final settings = const PaintSettingsCodec().decode(kept);
    // What is drawn meanwhile goes on with what it began with.
    if (_gesture != null) return;
    if (brush == null && brushes.contains(settings.brush)) {
      _brush = settings.brush;
    }
    _tools = UnmodifiableMapView({..._tools, ...settings.tools, ...tools});
    _fillsShapes = fillsShapes ?? settings.fillsShapes;
    _publish();
  });

  void _remember() {
    _isSet = true;
    final memory = this.memory;
    if (memory == null) return;
    final settings = PaintSettings(
      brush: _brush,
      tools: _tools,
      fillsShapes: _fillsShapes,
    );
    unawaited(
      EditOp.memoryFailed.guard(
        what: _remembered,
        () => memory.write(
          _memoryKey,
          const PaintSettingsCodec().encode(settings),
        ),
      ),
    );
  }

  // --- Inside -----------------------------------------------------------------

  // Another input class has other reaches. Not in the middle of a gesture:
  // another policy would end it.
  void _pointWith(CanvasPointer pointer) {
    final next = _environment?.pointedWith(pointer.kind);
    if (next == null || _gesture != null) return;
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

  void _follows(CanvasPointer? pointer) => _mouse =
      pointer?.kind == PointerDeviceKind.mouse ? pointer!.position : null;

  void _updateBrushMark() {
    final (view, mouse) = (_view, _mouse);
    final isBrush =
        _selected == null &&
        _armed == null &&
        (_gesture == null || _gesture is _Stroke);
    _brushMark.value = view == null || mouse == null || !isBrush
        ? null
        : Rect.fromCircle(
            center: mouse,
            radius: _width(_brush) * view.scale / 2,
          );
  }

  // Ends the gesture as if it had not been.
  void _giveUp() {
    if (_gesture case _Reshape(:final before)) _items = before;
    _live = const [];
    _gesture = null;
    _guides.value = const [];
    _pointers.clear();
  }

  // Ends the gesture; what only had to finish is there.
  void _endNow() {
    if (_gesture case _Finish(:final item)) _commit(item);
    _giveUp();
  }

  // The picture moved under the finger, as a window that is resized does it:
  // what was made so far stays, and the finger does nothing more. Going on
  // would draw a line to the other place the finger is on now.
  void _keepNow() {
    final view = _view;
    if (view == null) return _endNow();
    switch (_gesture) {
      case final _Stroke gesture when _live.isNotEmpty:
        _finishStroke(gesture, view);
      case final _Draft gesture when gesture.shape != null:
        _finishDraft(gesture, view);
      case _Reshape():
        _settle();
        _gesture = null;
        _report();
      case _:
        break;
    }
    _endNow();
    if (_pointers.isNotEmpty) _gesture = const _Swallowed();
  }

  PaintPart? get _published {
    if (_items.isEmpty && _live.isEmpty) return null;
    final part = PaintPart([..._items, ..._live]);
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
      _Stroke() || _Draft() => const PaintPhase$Drawing(),
      _Finish() => const PaintPhase$Finishing(),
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
    armed: _armed,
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
    _needsFrames.value = _waits;
    _updateBrushMark();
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
  _Stroke(
    this.sampler, {
    required this.width,
    required Offset at,
    required this.canFill,
    required this.canBecomeShape,
  }) : start = at,
       restsAt = at;

  final StrokeSampler sampler;

  /// Of the line, in source pixels.
  final double width;

  /// Where the finger came down on the canvas.
  final Offset start;

  /// The time since then.
  Duration age = Duration.zero;

  /// Whether the finger still rests there, to paint over everything.
  bool canFill;

  /// How long the dot that does so has grown; null before it does.
  Duration? growing;

  /// Whether a pause makes a shape of the stroke.
  final bool canBecomeShape;

  /// Where the finger last paused, and for how long.
  Offset restsAt;
  Duration resting = Duration.zero;

  /// Whether the stroke was looked at in this pause.
  bool isAsked = false;

  /// The shape it looks like, and for how long that is offered.
  PaintShape? figure;
  Duration offered = Duration.zero;
}

/// A shape is drawn from corner to corner.
final class _Draft extends _Gesture {
  _Draft(this.kind, {required this.from});

  final PaintShapeKind kind;

  /// Where the pointer came down on the canvas.
  final Offset from;

  /// Whether it went further than a click does.
  bool hasLeft = false;

  /// The shape, once it is large enough to be one.
  PaintShape? shape;
}

/// Something drawn comes to its end by itself; what the pointers do meanwhile
/// is nothing.
final class _Finish extends _Gesture {
  _Finish(this.item, this.motion, {required this.frame, this.haptic});

  /// What is there in the end.
  final PaintItem item;

  final PaintMotion motion;

  /// What shows on the way, by how far it is.
  final List<PaintItem> Function(double t) frame;

  /// What is felt, and at which part of the time; null once it was.
  (double, PaintHaptic)? haptic;

  Duration elapsed = Duration.zero;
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
    this.snap,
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

  /// What may catch it; null when nothing does.
  final PaintShapeSnap? snap;
}

/// A pointer that does nothing until it is up.
final class _Swallowed extends _Gesture {
  const _Swallowed();
}

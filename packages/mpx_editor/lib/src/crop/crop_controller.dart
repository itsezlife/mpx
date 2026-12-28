import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/canvas/canvas.dart';
import 'package:mpx_editor/src/crop/crop_frame.dart';
import 'package:mpx_editor/src/crop/crop_grid_fade.dart';
import 'package:mpx_editor/src/crop/crop_motion.dart';
import 'package:mpx_editor/src/crop/crop_policy.dart';
import 'package:mpx_editor/src/crop/crop_pose.dart';
import 'package:mpx_editor/src/crop/crop_ratio.dart';
import 'package:mpx_editor/src/crop/crop_resize.dart';
import 'package:mpx_editor/src/crop/crop_scene.dart';
import 'package:mpx_editor/src/crop/crop_state.dart';
import 'package:mpx_editor/src/crop/crop_wheel_drag.dart';
import 'package:mpx_editor/src/policy/edit_environment.dart';
import 'package:mpx_editor/src/policy/edit_tool.dart';

/// The crop of one picture, without a widget: its state, its commands and
/// what fingers do to it.
///
/// It takes and gives the recipe's [GeometryPart] and knows nothing of the
/// rest of the recipe:
///
/// ```dart
/// final crop = CropController(
///   source: const MediaDimensions(4000, 3000),
///   frame: const CropFrame.locked(ratio: 1, shape: CropShape.ellipse()),
/// );
/// crop.turn();
/// final part = crop.value.geometry;
/// ```
///
/// That much works on its own. A canvas adds a screen to it: as a
/// [CanvasTool] it gets the place for the frame, pointers and time from it,
/// and `CropView` draws its [scene]. Without a canvas (or a [layout]) there is
/// nothing to move across, so every command ends at once.
///
/// The [value] is for the controls around the canvas. What happens once (a
/// finished step, a notch of the wheel) comes through [addEventListener].
///
/// While a movement or another gesture runs, input is dropped, not queued: a
/// burst of taps on a button is one turn.
final class CropController
    with CanvasTool
    implements ValueListenable<CropState> {
  /// Creates the crop of a picture of [source] size, upright, from
  /// [geometry] (null for the whole picture).
  ///
  /// Under a fixed [frame] the crop always has its ratio, so [value] may hold
  /// a geometry where none was given.
  ///
  /// [policy] and [motion] are the presets of [environment] when null, and
  /// that is this platform's when null. A policy that was not given goes on
  /// following what the user points with. [hasWheel] is the
  /// policy's when null; a host that offers the wheel as a tool says so here.
  /// [suggestedAngle] levels the picture; where the policy offers it, an
  /// untouched picture can take it with [reset].
  CropController({
    required MediaDimensions source,
    GeometryPart? geometry,
    CropFrame frame = const CropFrame.free(),
    EditSourceKind kind = EditSourceKind.photo,
    CropPolicy? policy,
    CropMotion? motion,
    bool? hasWheel,
    EditAngle? suggestedAngle,
    EditEnvironment? environment,
  }) : this._(
         source: source,
         geometry: geometry,
         frame: frame,
         kind: kind,
         policy: policy,
         motion: motion,
         hasWheel: hasWheel,
         suggestedAngle: suggestedAngle,
         environment: environment ?? EditEnvironment.forPlatform(),
       );

  CropController._({
    required this.source,
    required GeometryPart? geometry,
    required CropFrame frame,
    required this.kind,
    required CropPolicy? policy,
    required CropMotion? motion,
    required bool? hasWheel,
    required this.suggestedAngle,
    required EditEnvironment environment,
  }) : _asked = frame,
       _policy = policy ?? CropPolicy.forEnvironment(environment),
       _environment = policy == null ? environment : null,
       motion = motion ?? CropMotion.forEnvironment(environment),
       _wheelChoice = hasWheel {
    _adopt(geometry);
    _reported = _published;
    _grid.rest(_gridAtRest);
    _state = ValueNotifier(_buildState());
  }

  /// Scrolls closer together than this are one.
  static const Duration _scrollThrottle = Duration(milliseconds: 20);

  /// A scroll that pauses for this long is over.
  static const Duration _scrollEnd = Duration(milliseconds: 200);

  /// The picture's size, upright.
  final MediaDimensions source;

  /// The frame the scenario asks for.
  CropFrame get frame => _asked;
  CropFrame _asked;

  /// The corners a user may choose for a frame with round ones, as
  /// [CropShape$RoundedRect.radius]; empty where there is no choice.
  List<double> get cornerRadii => switch (frame.shape) {
    CropShape$RoundedRect() => _policy.cornerRadii,
    CropShape$Rect() || CropShape$Ellipse() => const [],
  };

  /// Draws a frame with round corners with those of [radius]; another frame
  /// has none to change.
  void setCornerRadius(double radius) {
    if (frame case CropFrame(:final ratio?, shape: CropShape$RoundedRect())) {
      _asked = CropFrame.locked(
        ratio: ratio,
        shape: CropShape.roundedRect(radius),
      );
      _publish();
    }
  }

  /// What is cropped.
  final EditSourceKind kind;

  /// The angle that levels the picture, when something knows it.
  final EditAngle? suggestedAngle;

  final bool? _wheelChoice;
  CropPolicy _policy;
  bool _isDisposed = false;
  // What the policy is the preset of; null when it is the host's.
  EditEnvironment? _environment;

  late final ValueNotifier<CropState> _state;
  final ValueNotifier<CropScene?> _scene = ValueNotifier(null);
  final ValueNotifier<Float64List?> _placementOnCanvas = ValueNotifier(null);
  final ValueNotifier<bool> _needsFrames = ValueNotifier(false);
  final ObserverList<ValueChanged<CropEvent>> _listeners = ObserverList();
  final List<CropEvent> _pending = [];

  // The live crop. It may hang off the picture during a gesture; `_part` is
  // the same crop as a recipe may hold it, always.
  late CropPose _pose;
  late GeometryPart _part;
  // How deep the last committed crop is zoomed: one opened deeper than the
  // policy's limit is not pushed back out by a pan.
  double _depth = 1;
  // The user's ratio, of the kept rectangle before quarter turns.
  EditRatio? _lock;
  GeometryPart? _reported;

  Rect? _area;
  // Where the frame is; away from its rest while and after a handle is held.
  Rect _frame = Rect.zero;

  CropPhase _phase = const CropPhase$Idle();
  _Movement? _movement;
  Duration? _fillWait;
  // Set while a gesture is brought to its end with nobody to watch.
  bool _instant = false;

  // --- What it is -------------------------------------------------------------

  @override
  CropState get value => _state.value;

  /// What to draw; null before [layout]. It changes with every frame of a
  /// movement.
  ValueListenable<CropScene?> get scene => _scene;

  /// The [scene]'s matrix.
  @override
  ValueListenable<Float64List?> get placement => _placementOnCanvas;

  @override
  ValueListenable<bool> get needsFrames => _needsFrames;

  /// How the crop answers. Another policy ends what is going on; one that was
  /// set stays, whatever the user points with.
  CropPolicy get policy => _policy;
  set policy(CropPolicy policy) {
    _environment = null;
    _follow(policy);
  }

  void _follow(CropPolicy policy) {
    if (policy == _policy) return;
    _finish();
    _policy = policy;
    if (_area != null) _frame = _restFrame(_pose);
    _grid.rest(_gridAtRest);
    _publish();
  }

  /// How the crop moves by itself. Another motion holds from the next
  /// movement on.
  CropMotion motion;

  /// What a drag moves here.
  CropManner get manner =>
      frame.isLocked ? _policy.fixedManner : _policy.manner;

  /// Whether the angle can be turned freely.
  bool get hasWheel =>
      _wheelChoice ?? (!frame.isLocked && _policy.wheelOn.contains(kind));

  /// The ratio list as it reads now; empty when the scenario fixed the frame.
  List<CropRatio> get ratios {
    if (frame.isLocked) return const [];
    final shown = _pose.shown;
    return [
      for (final ratio in _policy.ratios)
        _policy.ratiosFollowFrame && shown.height > shown.width
            ? ratio.inverted
            : ratio,
    ];
  }

  /// Whether [ratio] is the locked one.
  bool isLockedTo(CropRatio ratio) =>
      _lock != null && ratio.resolve(_pictureRatio) == _shownLock;

  @override
  void addListener(VoidCallback listener) => _state.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _state.removeListener(listener);

  /// Calls [listener] for every [CropEvent], after the [value] it comes with.
  void addEventListener(ValueChanged<CropEvent> listener) =>
      _listeners.add(listener);

  /// Stops calling [listener].
  void removeEventListener(ValueChanged<CropEvent> listener) =>
      _listeners.remove(listener);

  /// Releases the controller.
  void dispose() {
    _isDisposed = true;
    _wheelDrag = null;
    _state.dispose();
    _scene.dispose();
    _placementOnCanvas.dispose();
    _needsFrames.dispose();
  }

  // --- Commands ---------------------------------------------------------------

  /// Turns the crop by a right angle.
  void turn() {
    if (!_takesCommand()) return;
    final before = _placement;
    final step = _policy.turnsClockwise ? 1 : -1;
    switch (_policy.turn) {
      case CropTurn.whole:
        final whole = _whole(_pose.turns, mirrored: _pose.mirrored);
        final middle = _restOf(whole);
        final target = _whole(whole.turns + step, mirrored: whole.mirrored);
        _commit(target, lock: null);
        _move(CropSettle.turn, [
          _Leg(before, middle, motion.whole),
          _Leg(middle, _turned(middle, target, step), motion.turn),
        ]);
      case CropTurn.asIs:
        final target = _refit(_pose.copyWith(turns: _pose.turns + step));
        _commit(target, lock: _lock);
        _move(CropSettle.turn, [
          _Leg(before, _turned(before, target, step), motion.turn),
        ]);
      case CropTurn.straight:
        final turns = _nearestQuarter + step;
        final ratio = _shownLock;
        final target = _whole(
          _pose.turns + turns,
          mirrored: _pose.mirrored,
          ratio: ratio?.value,
        );
        _commit(target, lock: _lockOf(ratio, target.turns));
        _move(CropSettle.turn, [
          _Leg(before, _turned(before, target, turns), motion.turn),
        ]);
    }
  }

  /// Flips the crop left to right, as it is seen.
  void mirror() {
    if (!_takesCommand()) return;
    final before = _placement.withMirrored(mirrored: !_pose.mirrored);
    // A flip across the screen after the turns is a flip before the opposite
    // turns, which is how the recipe reads.
    _commit(
      _pose.copyWith(mirrored: !_pose.mirrored, turns: -_pose.turns),
      lock: _lock,
    );
    _move(CropSettle.mirror, [
      _Leg(before, _restOf(_pose).nearQuarter(before.quarter), motion.mirror),
    ]);
  }

  /// Locks the crop to [ratio], or frees it. Nothing when the scenario fixed
  /// the frame.
  void setRatio(CropRatio ratio) {
    if (frame.isLocked || !_takesCommand()) return;
    final before = _placement;
    final shown = ratio.resolve(_pictureRatio);
    if (shown == null) {
      _commit(_pose, lock: null);
      _move(CropSettle.ratio, const [], keepsFrame: true);
      return;
    }
    final value = shown.value;
    var turns = 0;
    final CropPose target;
    switch (_policy.ratioFit) {
      case CropRatioFit.inside:
        target = _pose.largestIn(_pose.shown, value);
      case CropRatioFit.sameWidth:
        final width = _pose.shown.width;
        target = _pose
            .copyWith(shown: Size(width, width / value))
            .coveredBy(_size);
      case CropRatioFit.largest:
        target = _pose
            .largestIn(_shownSource(_pose.turns), value)
            .coveredBy(_size);
      case CropRatioFit.whole:
        turns = _nearestQuarter;
        target = _whole(
          _pose.turns + turns,
          mirrored: _pose.mirrored,
          ratio: value,
        );
    }
    _commit(target, lock: _lockOf(shown, target.turns));
    _move(CropSettle.ratio, [
      _Leg(before, _turned(before, target, turns), motion.ratio),
    ]);
  }

  /// The ratio control was pressed: unlocks the ratio and returns true where
  /// the policy does that, or returns false for the list to open.
  bool unlockRatio() {
    if (!_policy.pressUnlocksRatio || _lock == null) return false;
    setRatio(const CropRatio.free());
    return true;
  }

  /// Sets the wheel's angle at once, inside its range: for a control that is
  /// not dragged. Nothing without a wheel.
  void setAngle(EditAngle angle) {
    if (!hasWheel || !_takesCommand()) return;
    final range = _policy.wheel.range;
    _turnTo(angle.degrees.clamp(-range, range).toDouble());
    _endTurning();
    _publish();
  }

  /// Back to the untouched picture; or, when the state offers
  /// [CropReset.auto], to the suggested angle.
  void reset() {
    if (!_takesCommand()) return;
    final before = _placement;
    final CropPose target;
    if (_resetOffer == CropReset.auto) {
      final range = _policy.wheel.range;
      final angle = suggestedAngle!.degrees.clamp(-range, range).toDouble();
      target = _pose.copyWith(degrees: angle).coveredBy(_size);
    } else {
      target = _whole(0, mirrored: false);
    }
    final untouched = _pose;
    _commit(target, lock: null);
    if (target.degrees != 0) _wheelBase = untouched;
    final from = before.withMirrored(mirrored: target.mirrored);
    _move(CropSettle.reset, [
      _Leg(from, _restOf(_pose).nearQuarter(from.quarter), motion.reset),
    ]);
  }

  /// Takes [geometry] as it is, from a history or a cancelled tool: at once,
  /// without a step, dropping what is going on.
  void restore(GeometryPart? geometry) {
    _drop();
    _adopt(geometry);
    if (_area != null) _frame = _restFrame(_pose);
    _reported = _published;
    _publish();
  }

  // --- The canvas -------------------------------------------------------------

  /// Gives the place the frame may take, in the canvas's coordinates and
  /// without its margins; null when the canvas goes away.
  ///
  /// Another place ends what is going on. It calls the listeners, so call it
  /// outside of a build.
  void layout(Rect? area) {
    final place = area == null || area.isEmpty ? null : area;
    // A view that goes tells it after the frame, when the owner of both may
    // have released the crop already.
    if (place == _area || _isDisposed) return;
    _finish();
    _area = place;
    _frame = place == null ? Rect.zero : _restFrame(_pose);
    _publish();
  }

  @override
  void viewChanged(CanvasView? view) => layout(view?.area);

  @override
  void advance(Duration elapsed) {
    if (!_needsFrames.value) return;
    _advanceMovement(elapsed);
    _advanceWheel(elapsed);
    _advanceScroll(elapsed);
    _advanceFillWait(elapsed);
    _grid.advance(elapsed, motion);
    _publish();
  }

  /// The handle at [position], or null: a corner before an edge, and the
  /// nearest of two corners.
  CropHandle? handleAt(Offset position) {
    CropHandle? result;
    var nearest = double.infinity;
    for (final MapEntry(key: handle, value: box) in _handles.entries) {
      if (!box.contains(position)) continue;
      if (!handle.isCorner) {
        result ??= handle;
        continue;
      }
      final distance = (box.center - position).distance;
      if (distance < nearest) {
        nearest = distance;
        result = handle;
      }
    }
    return result;
  }

  // --- Pointers ---------------------------------------------------------------

  // The fingers that were taken, in order of arrival: where each is, and
  // where its pan would start from.
  final Map<int, Offset> _pointers = {};
  final Map<int, Offset> _origins = {};
  _Drag? _drag;

  /// A pointer came down. Returns whether the crop took it.
  ///
  /// A handle is held at once. Elsewhere one pointer pans once it passes the
  /// slop, and a second one zooms, if the picture is what moves; when the
  /// frame is, only a pointer inside it counts. A second pointer beside a
  /// held handle, a third one and a mouse's right button are not taken.
  @override
  bool pointerDown(CanvasPointer pointer) {
    final CanvasPointer(:id, :position) = pointer;
    if (_area == null || !position.isFinite || pointer.isSecondary) {
      return false;
    }
    _pointWith(pointer);
    _endScroll();
    final handle = _pointers.isEmpty ? handleAt(position) : null;
    final isTaken = switch (_phase) {
      CropPhase$Idle() =>
        _pointers.isEmpty
            ? handle != null ||
                  manner == CropManner.pictureUnderFrame ||
                  _frame.contains(position)
            : _canPinch,
      CropPhase$Moving() => _pointers.isNotEmpty && _canPinch,
      _ => false,
    };
    if (!isTaken) {
      _publish();
      return false;
    }
    _fillWait = null;
    _pointers[id] = position;
    _origins[id] = position;
    if (handle != null) {
      _startResize(handle, position);
    } else if (_pointers.length == 2) {
      _startMove(_focus, span: _span);
    } else if (_policy.gridOnPress) {
      _showGrid(_policy.gridWhileMoving);
    }
    _publish();
    return true;
  }

  @override
  void pointerMove(CanvasPointer pointer) {
    final CanvasPointer(:id, :position) = pointer;
    if (!_pointers.containsKey(id) || !position.isFinite) return;
    _pointers[id] = position;
    switch (_drag) {
      case final _Resize drag:
        _resizeTo(drag, position);
      case final _Move drag:
        _moveTo(
          drag,
          _focus,
          scale: drag.span == null ? 1 : _span / drag.span!,
        );
      case null:
        if (_phase is! CropPhase$Idle) {
          // What the finger does during a movement is not a pan to catch up.
          _origins[id] = position;
          return;
        }
        final origin = _origins[id]!;
        final way = position - origin;
        if (way.distance <= _policy.panSlop) return;
        final drag = _startMove(
          origin + way * (_policy.panSlop / way.distance),
        );
        _moveTo(drag, position);
    }
    _publish();
  }

  @override
  void pointerUp(CanvasPointer pointer) => _lift(pointer.id);

  /// The same as an end: a crop left half way is still what the user sees.
  @override
  void pointerCancel(int pointer) => _lift(pointer);

  void _lift(int pointer) {
    if (_pointers.remove(pointer) == null) return;
    _origins.remove(pointer);
    if (_drag is _Move && _pointers.isNotEmpty) {
      _startMove(_focus);
    } else if (_drag != null) {
      _endDrag();
    } else if (_pointers.isEmpty && _phase is CropPhase$Idle) {
      _waitToFill();
      if (_policy.gridOnPress) _hideGrid();
    }
    _publish();
  }

  // A finger needs larger handles than a mouse. Not in the middle of a
  // gesture: another policy would end it.
  void _pointWith(CanvasPointer pointer) {
    final next = _environment?.pointedWith(pointer.kind);
    if (next == null || _pointers.isNotEmpty) return;
    if (_phase is! CropPhase$Idle) return;
    _environment = next;
    _follow(CropPolicy.forEnvironment(next));
  }

  /// The cursor over a handle, or over a place that moves something.
  @override
  MouseCursor hover(CanvasPointer? pointer) {
    if (pointer == null || _area == null) return MouseCursor.defer;
    _pointWith(pointer);
    return switch (handleAt(pointer.position)) {
      CropHandle.topLeft ||
      CropHandle.bottomRight => SystemMouseCursors.resizeUpLeftDownRight,
      CropHandle.topRight ||
      CropHandle.bottomLeft => SystemMouseCursors.resizeUpRightDownLeft,
      CropHandle.top || CropHandle.bottom => SystemMouseCursors.resizeUpDown,
      CropHandle.left || CropHandle.right => SystemMouseCursors.resizeLeftRight,
      null
          when manner == CropManner.pictureUnderFrame ||
              _frame.contains(pointer.position) =>
        SystemMouseCursors.move,
      null => MouseCursor.defer,
    };
  }

  @override
  bool startTransform(Offset focus) {
    if (_area == null || manner != CropManner.pictureUnderFrame) return false;
    if (_pointers.isNotEmpty || !_takesCommand() || !focus.isFinite) {
      return false;
    }
    _startMove(focus, span: 1);
    _publish();
    return true;
  }

  /// The trackpad gesture is at [pan] and [scale], both since its start; the
  /// picture is not turned by hand.
  @override
  void updateTransform({
    Offset pan = Offset.zero,
    double scale = 1,
    double rotation = 0,
  }) {
    final drag = _drag;
    if (drag is! _Move || _pointers.isNotEmpty || !pan.isFinite) return;
    _moveTo(drag, drag.focus + pan, scale: scale);
    _publish();
  }

  @override
  void endTransform() {
    if (_drag is! _Move || _pointers.isNotEmpty) return;
    _endDrag();
    _publish();
  }

  bool get _canPinch =>
      _pointers.length == 1 && manner == CropManner.pictureUnderFrame;

  Offset get _focus => _pointers.length == 1
      ? _pointers.values.first
      : Offset.lerp(_pointers.values.first, _pointers.values.last, 0.5)!;

  // Two fingers on one spot have no span to compare with.
  double get _span => _pointers.length < 2
      ? 1
      : math.max(1, (_pointers.values.first - _pointers.values.last).distance);

  // --- Pan and zoom -----------------------------------------------------------

  _Move _startMove(Offset focus, {double? span}) {
    // A second finger goes on from where the first one asked to be, not from
    // where the pull past the edge let it: pulled twice, the picture jumps.
    final base = switch (_drag) {
      _Move(:final wanted) => wanted,
      _ => _pose,
    };
    final drag = _Move(
      base: base,
      placement: CropPlacement.of(base, _frame),
      focus: focus,
      span: span,
    );
    _drag = drag;
    _fillWait = null;
    _wheelBase = null;
    _phase = const CropPhase$Moving();
    _showGrid(_policy.gridWhileMoving);
    return drag;
  }

  void _moveTo(_Move drag, Offset focus, {double scale = 1}) {
    if (!scale.isFinite || scale <= 0) return;
    final base = drag.base;
    if (manner == CropManner.frameOverPicture) {
      final moved = base.copyWith(
        center: base.center + drag.placement.stepToSource(focus - drag.focus),
      );
      drag.wanted = moved;
      _pose = moved.copyWith(center: moved.insideCenter(_size));
      _frame = _restFrame(_pose);
      _round();
      return;
    }

    final held = drag.placement.toSource(drag.focus);
    final reach = drag.placement.stepToSource(focus - _frame.center);
    CropPose at(double factor) =>
        base.copyWith(size: base.size / factor, center: held - reach / factor);
    // Far out there is nothing left to see, and a size to divide by.
    final factor = math.max(scale, _least(base) / 10);
    drag.wanted = at(factor);
    _pose = _pulled(at(_pulledFactor(base, factor)));
    _round();
  }

  /// The zoom factor at which [pose] just covers its rectangle.
  double _least(CropPose pose) => 1 / pose.roomIn(_size);

  double get _maxZoom =>
      frame.isLocked ? _policy.fixedMaxZoom : _policy.maxZoom;

  // The largest zoom factor from [pose]; covering the frame comes first.
  double _most(CropPose pose) =>
      math.max(math.max(_maxZoom, _depth) / pose.zoomIn(_size), _least(pose));

  double _pulledFactor(CropPose base, double factor) {
    final least = _least(base);
    final most = _most(base);
    return switch (_policy.overpull) {
      CropOverpull.free => math.min(factor, most),
      CropOverpull.none ||
      CropOverpull.quarter => factor.clamp(least, most).toDouble(),
      CropOverpull.rubberBand when factor > most =>
        most * math.sqrt(factor / most),
      CropOverpull.rubberBand when factor < least =>
        least * math.sqrt(factor / least),
      CropOverpull.rubberBand => factor,
    };
  }

  CropPose _pulled(CropPose pose) {
    final inside = pose.insideCenter(_size);
    final excess = pose.center - inside;
    final past = switch (_policy.overpull) {
      CropOverpull.free => excess,
      CropOverpull.none => Offset.zero,
      CropOverpull.quarter => excess / 4,
      CropOverpull.rubberBand => Offset(
        _rubber(excess.dx, pose.bounds.width),
        _rubber(excess.dy, pose.bounds.height),
      ),
    };
    return pose.copyWith(center: inside + past);
  }

  // A pull of any length stays under one [extent], and starts at about half
  // the finger's speed.
  static double _rubber(double excess, double extent) =>
      excess.sign * extent * (1 - 1 / (excess.abs() * 0.55 / extent + 1));

  // --- Handles ----------------------------------------------------------------

  void _startResize(CropHandle handle, Offset position) {
    final placement = _placement;
    final minSide = kind == EditSourceKind.photo
        ? _policy.minFrameSide
        : _policy.minVideoFrameSide;
    final least = _shownSource(_pose.turns) / _maxZoom * placement.scale;
    _drag = _Resize(
      base: _pose,
      placement: placement,
      position: position,
      rule: CropResize(
        handle: handle,
        start: _frame,
        limits: switch (manner) {
          CropManner.pictureUnderFrame => _area!,
          CropManner.frameOverPicture => _pictureOnScreen,
        },
        minSize: Size(
          math.max(minSide, least.width),
          math.max(minSide, least.height),
        ),
        ratio: frame.ratio ?? _shownLock?.value,
      ),
    );
    _wheelBase = null;
    _phase = CropPhase$Resizing(handle);
    _showGrid(_policy.gridWhileResizing);
  }

  void _resizeTo(_Resize drag, Offset position) {
    final frame = drag.rule.at(position - drag.position);
    _pose = drag.base
        .copyWith(
          center: drag.placement.toSource(frame.center),
          shown: frame.size / drag.placement.scale,
        )
        .coveredBy(_size);
    _frame = switch (manner) {
      CropManner.pictureUnderFrame => frame,
      CropManner.frameOverPicture => _restFrame(_pose),
    };
    _round();
  }

  Map<CropHandle, Rect> get _handles {
    if (_area == null) return const {};
    final isOver = manner == CropManner.frameOverPicture;
    if (frame.isLocked && !isOver) return const {};
    final hasEdges =
        !frame.isLocked && (_lock == null || _policy.edgesWhenLocked);
    final extent = _policy.handleExtent;
    final rect = _frame;
    final between = Size(rect.width - extent, rect.height - extent);
    return {
      for (final handle in CropHandle.values)
        if (handle.isCorner ||
            (hasEdges && (handle.x == 0 ? between.width : between.height) > 0))
          handle: Rect.fromCenter(
            center: Offset(
              rect.center.dx + handle.x * rect.width / 2,
              rect.center.dy + handle.y * rect.height / 2,
            ),
            width: handle.x == 0 ? between.width : extent,
            height: handle.y == 0 ? between.height : extent,
          ),
    };
  }

  void _endDrag() {
    final drag = _drag;
    _drag = null;
    switch (drag) {
      case _Move():
        final before = _placement;
        _commit(_settled(_pose), lock: _lock);
        if (manner == CropManner.frameOverPicture) {
          _frame = _restFrame(_pose);
          _move(CropSettle.fitBack, const []);
        } else {
          _move(CropSettle.fitBack, [
            _Leg(before, _placement, motion.fitBack),
          ], keepsFrame: true);
        }
      case _Resize():
        _commit(_pose, lock: _lock);
        _phase = const CropPhase$Idle();
        _waitToFill();
        _hideGrid();
      case null:
    }
    _report();
  }

  // [pose] with its zoom inside the limits and the picture over its frame.
  CropPose _settled(CropPose pose) => pose
      .copyWith(size: pose.size / math.min(1, _most(pose)))
      .coveredBy(_size);

  // The frame goes back to its place, after the wait if there is one.
  void _waitToFill() {
    if (_area == null || _movement != null) return;
    if (_placement.isCloseTo(_restOf(_pose))) {
      _frame = _restFrame(_pose);
    } else if (motion.fillDelay == Duration.zero || _instant) {
      _fill();
    } else {
      _fillWait = motion.fillDelay;
    }
  }

  void _fill() {
    _fillWait = null;
    _move(CropSettle.fill, [_Leg(_placement, _restOf(_pose), motion.fill)]);
  }

  void _advanceFillWait(Duration elapsed) {
    final wait = _fillWait;
    if (wait == null) return;
    if (wait > elapsed) {
      _fillWait = wait - elapsed;
    } else {
      _fill();
    }
  }

  // --- The wheel --------------------------------------------------------------

  // The crop the wheel turns, before it did: every angle is taken from it, so
  // turning back gives the crop back. Anything else the user does ends it.
  CropPose? _wheelBase;
  CropWheelDrag? _wheelDrag;

  /// The angle wheel is held. Returns whether the crop took it.
  bool startWheel() {
    if (!hasWheel || _pointers.isNotEmpty || !_takesCommand()) return false;
    _fillWait = null;
    _wheelDrag = CropWheelDrag(_policy.wheel, _pose.degrees);
    _phase = const CropPhase$Turning();
    _showGrid(_policy.gridWhileTurning);
    _publish();
    return true;
  }

  /// The held wheel moved by [delta] logical pixels; to the left turns the
  /// picture clockwise.
  void moveWheel(double delta) {
    final drag = _wheelDrag;
    if (drag == null || !delta.isFinite) return;
    drag.moveBy(delta);
    _followWheel(drag);
    _publish();
  }

  /// The wheel was let go.
  void endWheel() {
    if (_wheelDrag == null) return;
    _wheelDrag = null;
    _phase = const CropPhase$Idle();
    _endTurning();
    _waitToFill();
    _hideGrid();
    _publish();
  }

  void _advanceWheel(Duration elapsed) {
    final drag = _wheelDrag;
    if (drag == null || !drag.needsFrames) return;
    drag.advance(elapsed);
    _followWheel(drag);
  }

  void _followWheel(CropWheelDrag drag) {
    final (from, to) = (_pose.degrees, drag.degrees);
    if (from == to) return;
    _turnTo(to);
    final notch = _policy.wheel.notch;
    if (notch == null) return;
    if (drag.isAtEnd) {
      _pending.add(const CropEvent$Notch(isEnd: true));
    } else if ((from / notch).floor() != (to / notch).floor()) {
      _pending.add(const CropEvent$Notch(isEnd: false));
    }
  }

  void _turnTo(double degrees) {
    final base = _wheelBase ??= _pose;
    _pose = base.copyWith(degrees: degrees).coveredBy(_size);
    if (manner == CropManner.frameOverPicture && _area != null) {
      _frame = _restFrame(_pose);
    }
    _round();
  }

  void _endTurning() {
    final base = _wheelBase;
    final pose = _pose.normalized;
    final isQuarter = pose.turns != _pose.turns;
    _commit(pose, lock: isQuarter ? _lock?.inverted : _lock);
    _wheelBase = isQuarter ? null : base;
    _report();
  }

  // --- Scroll -----------------------------------------------------------------

  // Since the last scroll that counted; null when none is going on.
  Duration? _sinceScroll;

  /// A scroll over the canvas: down zooms in, up zooms out, one step each.
  /// Returns whether the crop took it.
  @override
  bool scroll(Offset position, Offset delta) {
    final way = delta.dy;
    if (_area == null ||
        !_policy.scrollZooms ||
        manner != CropManner.pictureUnderFrame ||
        way == 0 ||
        !way.isFinite) {
      return false;
    }
    final since = _sinceScroll;
    if (since == null) {
      if (_phase is! CropPhase$Idle || _pointers.isNotEmpty) return false;
      _phase = const CropPhase$Moving();
      _fillWait = null;
      _wheelBase = null;
      _showGrid(_policy.gridWhileMoving);
    } else if (since < _scrollThrottle) {
      return true;
    }
    _sinceScroll = Duration.zero;
    final factor = (way < 0 ? 0.9 : 1.1)
        .clamp(_least(_pose), _most(_pose))
        .toDouble();
    _pose = _pose.copyWith(size: _pose.size / factor);
    _pose = _pose.copyWith(center: _pose.insideCenter(_size));
    _round();
    _publish();
    return true;
  }

  void _advanceScroll(Duration elapsed) {
    final since = _sinceScroll;
    if (since == null) return;
    _sinceScroll = since + elapsed;
    if (_sinceScroll! >= _scrollEnd) _endScroll();
  }

  void _endScroll() {
    if (_sinceScroll == null) return;
    _sinceScroll = null;
    _phase = const CropPhase$Idle();
    _commit(_settled(_pose), lock: _lock);
    _waitToFill();
    _hideGrid();
    _report();
  }

  // --- The grid ---------------------------------------------------------------

  final CropGridFade _grid = CropGridFade();

  CropGrid get _gridAtRest =>
      frame.isLocked ? CropGrid.none : _policy.gridAtRest;

  void _showGrid(CropGrid grid) {
    if (!frame.isLocked || _policy.gridOnPress) _grid.show(grid, motion);
  }

  void _hideGrid() =>
      _instant ? _grid.rest(_gridAtRest) : _grid.hide(_gridAtRest, motion);

  // --- Movements --------------------------------------------------------------

  /// Runs [legs] one after the other to where the crop already is; without a
  /// screen, or where nothing differs, it is there at once.
  void _move(CropSettle settle, List<_Leg> legs, {bool keepsFrame = false}) {
    if (_area != null && !keepsFrame) {
      _frame = _restFrame(_pose);
      _fillWait = null;
    }
    final left = [
      if (_area != null && !_instant)
        for (final leg in legs)
          if (!leg.timing.isDoneAt(Duration.zero) &&
              !leg.from.isCloseTo(leg.to))
            leg,
    ];
    if (left.isEmpty) {
      _arrive();
    } else {
      _movement = _Movement(left);
      _phase = CropPhase$Settling(settle);
    }
    _hideGrid();
    _report();
    _publish();
  }

  void _advanceMovement(Duration elapsed) {
    final movement = _movement;
    if (movement == null) return;
    movement.elapsed += elapsed;
    if (!movement.leg.timing.isDoneAt(movement.elapsed)) return;
    movement
      ..legs.removeAt(0)
      ..elapsed = Duration.zero;
    if (movement.legs.isEmpty) _arrive();
  }

  void _arrive() {
    _movement = null;
    _phase = const CropPhase$Idle();
    // A finger that stayed down pans from where it is now.
    _origins.addAll(_pointers);
    if (_pointers.isEmpty) _waitToFill();
  }

  // Whether a command may start now. A scroll has no end of its own, so a
  // command ends it.
  bool _takesCommand() {
    _endScroll();
    return _phase is CropPhase$Idle;
  }

  // Ends what is going on where it would end, at once.
  void _finish() {
    _instant = true;
    _endScroll();
    if (_wheelDrag != null) endWheel();
    _pointers.clear();
    _origins.clear();
    if (_drag != null) _endDrag();
    if (_movement != null) _arrive();
    _instant = false;
    _fillWait = null;
    _grid.rest(_gridAtRest);
  }

  // Forgets what is going on.
  void _drop() {
    _sinceScroll = null;
    _wheelDrag = null;
    _drag = null;
    _pointers.clear();
    _origins.clear();
    _movement = null;
    _fillWait = null;
    _phase = const CropPhase$Idle();
    _grid.rest(_gridAtRest);
  }

  // --- Geometry ---------------------------------------------------------------

  Size get _size => Size(source.width.toDouble(), source.height.toDouble());

  Size _shownSource(int turns) => turns.isOdd ? _size.flipped : _size;

  EditRatio get _pictureRatio {
    final ratio = EditRatio(source.width, source.height);
    return _pose.isSideways ? ratio.inverted : ratio;
  }

  EditRatio? get _shownLock => _lockOf(_lock, _pose.turns);

  // A ratio on screen as it is before [turns], or the reverse.
  static EditRatio? _lockOf(EditRatio? ratio, int turns) =>
      turns.isOdd ? ratio?.inverted : ratio;

  // How many quarter turns, as seen, the wheel's angle is nearest to.
  int get _nearestQuarter {
    final quarters = (_pose.degrees / 90).round();
    return _pose.mirrored ? -quarters : quarters;
  }

  // The largest centred crop, upright under [turns]: of the frame's ratio,
  // else of [ratio], else the whole picture.
  CropPose _whole(int turns, {required bool mirrored, double? ratio}) {
    final box = _shownSource(turns);
    final wanted = frame.ratio ?? ratio;
    return CropPose(
      center: _size.center(Offset.zero),
      size: _size,
      mirrored: mirrored,
    ).copyWith(
      turns: turns,
      shown: wanted == null ? box : CropPose.largestOf(box, wanted),
    );
  }

  // [pose] with the fixed frame's ratio on screen and the zoom it had: a turn
  // took the ratio away.
  CropPose _refit(CropPose pose) {
    final ratio = frame.ratio;
    if (ratio == null || _hasRatio(pose, ratio)) return pose;
    final largest = CropPose.largestOf(_shownSource(pose.turns), ratio);
    return pose.copyWith(shown: largest / pose.zoomIn(_size)).coveredBy(_size);
  }

  // Looser than what rounding a small crop's sides can add up to.
  static bool _hasRatio(CropPose pose, double ratio) =>
      (pose.shown.width / pose.shown.height / ratio - 1).abs() < 0.01;

  void _adopt(GeometryPart? geometry) {
    final ratio = frame.ratio;
    var pose = geometry == null
        ? _whole(0, mirrored: false)
        : CropPose.of(geometry);
    if (ratio != null && !_hasRatio(pose, ratio)) {
      pose = pose.largestIn(pose.shown, ratio);
    }
    _wheelBase = null;
    _commit(pose, lock: ratio == null ? geometry?.ratio : null);
  }

  void _commit(CropPose pose, {required EditRatio? lock}) {
    _lock = lock;
    _part = pose.toPart(source, ratio: lock);
    _pose = CropPose.of(_part);
    _depth = _pose.zoomIn(_size);
    _wheelBase = null;
  }

  // The recipe's value of a crop still in a hand.
  void _round() => _part = _pose.toPart(source, ratio: _lock);

  GeometryPart? get _published => _part.isIdentityOn(source) ? null : _part;

  void _report() {
    if (_published == _reported) return;
    _reported = _published;
    _pending.add(CropEvent$Step(_reported));
  }

  // --- Places on screen -------------------------------------------------------

  CropPlacement get _placement => CropPlacement.of(_pose, _frame);

  CropPlacement _restOf(CropPose pose) =>
      CropPlacement.of(pose, _area == null ? Rect.zero : _restFrame(pose));

  // Where [target] rests, reached by [turns] quarter turns from [before]
  // rather than by the shorter way round.
  CropPlacement _turned(CropPlacement before, CropPose target, int turns) =>
      _restOf(target).withQuarter(before.quarter + turns * 90);

  Rect _restFrame(CropPose pose) {
    final area = _area!;
    if (manner == CropManner.pictureUnderFrame) {
      final size = CropPose.largestOf(area.size, pose.shown.aspectRatio);
      return Rect.fromCenter(
        center: area.center,
        width: size.width,
        height: size.height,
      );
    }
    final picture = _standing(pose);
    final size = pose.shown * picture.scale;
    return Rect.fromCenter(
      center: area.center + picture.stepToScreen(pose.center - picture.focus),
      width: size.width,
      height: size.height,
    );
  }

  // The whole picture as large as the area lets it be under [pose]'s turns:
  // what the frame moves over.
  CropPlacement _standing(CropPose pose) {
    final area = _area!;
    final whole = CropPose(
      center: _size.center(Offset.zero),
      size: _size,
      degrees: pose.degrees,
      turns: pose.turns,
      mirrored: pose.mirrored,
    );
    final box = whole.isSideways ? whole.bounds.flipped : whole.bounds;
    return CropPlacement(
      frame: area,
      focus: whole.center,
      scale: math.min(area.width / box.width, area.height / box.height),
      degrees: pose.degrees,
      quarter: pose.turns * 90,
      mirrored: pose.mirrored,
    );
  }

  Rect get _pictureOnScreen {
    final picture = _standing(_pose);
    final box = _shownSource(_pose.turns) * picture.scale;
    return Rect.fromCenter(
      center: _area!.center,
      width: box.width,
      height: box.height,
    );
  }

  // --- Telling ----------------------------------------------------------------

  CropReset get _resetOffer {
    final isUntouched = _part == _whole(0, mirrored: false).toPart(source);
    if (!isUntouched) return CropReset.reset;
    final angle = suggestedAngle;
    return _policy.auto && hasWheel && angle != null && angle != EditAngle.zero
        ? CropReset.auto
        : CropReset.none;
  }

  CropState _buildState() => CropState(
    geometry: _published,
    phase: _phase,
    angle: _part.angle,
    ratio: _shownLock,
    reset: switch (_resetOffer) {
      CropReset.reset when !_policy.reset => CropReset.none,
      final offer => offer,
    },
  );

  CropScene? _buildScene() {
    if (_area == null) return null;
    final placement = switch (_movement) {
      null => _placement,
      final movement => movement.placement,
    };
    return CropScene(
      frame: placement.frame,
      shape: frame.shape,
      matrix: placement.matrix,
      angle: placement.degrees,
      handles: _movement == null ? _handles : const {},
      grid: _grid.grid,
      gridOpacity: _grid.opacity,
    );
  }

  void _publish() {
    final scene = _buildScene();
    _scene.value = scene;
    // A list is equal to itself only: without this a grid's fade would draw
    // the picture again.
    if (!listEquals(_placementOnCanvas.value, scene?.matrix)) {
      _placementOnCanvas.value = scene?.matrix;
    }
    _needsFrames.value =
        _area != null &&
        (_movement != null ||
            _fillWait != null ||
            _sinceScroll != null ||
            (_wheelDrag?.needsFrames ?? false) ||
            _grid.needsFrames);
    _state.value = _buildState();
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

/// A gesture on the canvas, from the crop it began with.
sealed class _Drag {
  _Drag({required this.base, required this.placement});

  final CropPose base;
  final CropPlacement placement;
}

final class _Move extends _Drag {
  _Move({
    required super.base,
    required super.placement,
    required this.focus,
    this.span,
  }) : wanted = base;

  final Offset focus;

  /// The fingers' distance as it began; null for one finger.
  final double? span;

  /// The crop the fingers ask for, before the pull at the edge.
  CropPose wanted;
}

final class _Resize extends _Drag {
  _Resize({
    required super.base,
    required super.placement,
    required this.position,
    required this.rule,
  });

  final Offset position;
  final CropResize rule;
}

/// One part of a movement.
final class _Leg {
  const _Leg(this.from, this.to, this.timing);

  final CropPlacement from;
  final CropPlacement to;
  final CropTiming timing;
}

final class _Movement {
  _Movement(this.legs);

  final List<_Leg> legs;
  Duration elapsed = Duration.zero;

  _Leg get leg => legs.first;

  CropPlacement get placement =>
      CropPlacement.lerp(leg.from, leg.to, leg.timing.progressAt(elapsed));
}

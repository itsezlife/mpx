import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/canvas/canvas.dart';
import 'package:mpx_editor/src/cutout/cutout_contour.dart';
import 'package:mpx_editor/src/cutout/cutout_picture.dart';
import 'package:mpx_editor/src/cutout/cutout_policy.dart';
import 'package:mpx_editor/src/cutout/cutout_scene.dart';
import 'package:mpx_editor/src/cutout/cutout_state.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/stroke/stroke.dart';

/// Cutting an object out of one picture, without a widget: a subject picked
/// with a tap, the mask worked by hand, the outline.
///
/// It takes and gives the recipe's [CutoutPart] and knows nothing of the rest
/// of the recipe:
///
/// ```dart
/// final cutout = CutoutController(source: size, picture: picture)
///   ..look(segmenter);
/// // Once the offer is ready:
/// cutout.startPick();
/// // A tap on a subject cuts it out; then:
/// cutout
///   ..setBrush(MaskMode.erase)
///   ..toggleOutline();
/// ```
///
/// A canvas adds a screen to it: as a [CanvasTool] it gets pointers from it.
///
/// | A command, or | idle | picking | cutting | stroking |
/// | --- | --- | --- | --- | --- |
/// | [startPick] | when a subject was found and none is cut | | | |
/// | a tap on a subject | | cuts it out | nothing | |
/// | a finger that moves | works the mask, with a brush in hand | nothing | nothing | goes on |
/// | a second finger | the canvas's | the canvas's | the canvas's | ends the stroke without a trace |
/// | [setBrush], [setSize], [setOutline], [removeCut] | yes | ends the picking | | |
/// | [restore] | yes | ends the picking | drops the cut | drops the stroke |
///
/// While the outline's slider is held ([setOutline]) it is as idle, and any
/// other command ends that first. What a command may not do now is dropped, not
/// queued.
///
/// **A new cut starts the mask over**: strokes made before it go, in the same
/// step. So whatever is over a cut was made after it, and undoing takes the
/// strokes back first and the cut last.
final class CutoutController
    with CanvasTool
    implements ValueListenable<CutoutState> {
  /// Creates the cutout over a picture of [source] size, upright, from [part]
  /// (null for none).
  ///
  /// [policy] is the preset of [environment] when null, and that is this
  /// platform's when null. Without [picture] the mask is worked by hand only.
  CutoutController({
    required this.source,
    CutoutPart? part,
    this.picture,
    CutoutPolicy? policy,
    EditEnvironment? environment,
  }) : policy =
           policy ?? CutoutPolicy.forEnvironment(environment ?? _thisPlatform),
       _part = part,
       _reported = part {
    _state = ValueNotifier(_buildState());
  }

  static EditEnvironment get _thisPlatform => EditEnvironment(
    platform: EditPlatform.from(defaultTargetPlatform),
    width: EditWidthClass.narrow,
    input: EditInputClass.forPlatform(defaultTargetPlatform),
  );

  /// How far a finger may go and still be a tap, in logical pixels.
  static const double _tapReach = 18;

  /// The picture's size, upright.
  final MediaDimensions source;

  /// Who has the picture.
  final CutoutPicture? picture;

  /// How it answers.
  final CutoutPolicy policy;

  /// Whether what is not picked is gone at once, for a user who asked for
  /// less motion.
  bool reducesMotion = false;

  late final ValueNotifier<CutoutState> _state;
  final ValueNotifier<CutoutScene?> _scene = ValueNotifier(null);
  final ValueNotifier<Rect?> _brushMark = ValueNotifier(null);
  // Where the mouse is; null for a finger, which covers what it is on.
  Offset? _mouse;
  final ValueNotifier<bool> _needsFrames = ValueNotifier(false);
  final ObserverList<ValueChanged<CutoutEvent>> _listeners = ObserverList();
  bool _isDisposed = false;

  CutoutPart? _part;
  MaskMode? _brush;
  double _size = 0.5;
  bool _isSizing = false;
  bool _isOutlining = false;

  // What the last step left: a slider still held is not in it.
  CutoutPart? _reported;

  CanvasView? _view;
  final Map<int, Offset> _pointers = {};

  _Stroke? _stroke;
  _Pick? _pick;
  _Cut? _cut;

  // --- What it is -------------------------------------------------------------

  @override
  CutoutState get value => _state.value;

  /// What to draw over the picture while a subject is picked; null else.
  ValueListenable<CutoutScene?> get scene => _scene;

  /// How wide the brush is on the canvas, in logical pixels; null without a
  /// brush or a canvas.
  double? get brushWidth {
    final view = _view;
    return view == null || _brush == null ? null : _width * view.scale;
  }

  /// Where the brush would work under the mouse, on the canvas, and how large;
  /// null without a mouse over the canvas or without a brush.
  ValueListenable<Rect?> get brushMark => _brushMark;

  /// The middle of the place the picture lies in on the canvas; null without
  /// a canvas.
  Offset? get canvasCenter => _view?.area.center;

  @override
  void addListener(VoidCallback listener) => _state.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _state.removeListener(listener);

  /// Calls [listener] for every [CutoutEvent], after the [value] it comes
  /// with.
  void addEventListener(ValueChanged<CutoutEvent> listener) =>
      _listeners.add(listener);

  /// Stops calling [listener].
  void removeEventListener(ValueChanged<CutoutEvent> listener) =>
      _listeners.remove(listener);

  /// Releases the controller; the segmenter is its maker's.
  void dispose() {
    if (_isDisposed) return;
    stopLooking();
    _isDisposed = true;
    _dropCut();
    _state.dispose();
    _scene.dispose();
    _brushMark.dispose();
    _needsFrames.dispose();
  }

  // --- Looking for subjects ---------------------------------------------------

  SubjectSegmenter? _segmenter;
  Timer? _retry;
  CutoutOffer _offer = const CutoutOffer$None();
  // What was found, and how large the still was; null until something is.
  SegmentedStill? _found;
  List<Path>? _contours;
  // The masks made already: picked again, a subject is the same file.
  final Map<List<SegmentedInstance>, RecipeAssetId> _masks = {};

  /// Looks for subjects with [segmenter], once: the offer in the [value] says
  /// what came of it. While the segmenter gets its model it is asked again
  /// every `CutoutPolicy.retry`, until [stopLooking] or [dispose].
  ///
  /// A picture that has transparency already is cut out: nothing is looked
  /// for, and its own alpha is the mask.
  void look(SubjectSegmenter segmenter) {
    if (_isDisposed || picture == null || _segmenter != null) return;
    _segmenter = segmenter;
    segmenter.availability.addListener(_followSegmenter);
    segmenter.prepare();
    if (_segmenter != null && _offer is CutoutOffer$None) _followSegmenter();
  }

  /// Gives up looking; what was found stays.
  void stopLooking() {
    _retry?.cancel();
    _retry = null;
    _segmenter?.availability.removeListener(_followSegmenter);
    _segmenter = null;
    if (_isDisposed || _offer is CutoutOffer$Ready) return;
    _offer = const CutoutOffer$None();
    _publish();
  }

  void _followSegmenter() {
    // A run says itself what became of it.
    if (_offer is CutoutOffer$Looking || _offer is CutoutOffer$Ready) return;
    switch (_segmenter!.availability.value) {
      case SegmentationAvailability$Available():
        _retry?.cancel();
        _retry = null;
        unawaited(_run(_segmenter!));
      case SegmentationAvailability$Preparing(:final progress):
        _offer = CutoutOffer$Preparing(progress);
        _retry ??= Timer.periodic(policy.retry, (_) => _segmenter?.prepare());
        _publish();
      case SegmentationAvailability$Unavailable():
        _retry?.cancel();
        _retry = null;
        _offer = const CutoutOffer$None();
        _publish();
    }
  }

  Future<void> _run(SubjectSegmenter segmenter) async {
    bool isCurrent() => !_isDisposed && identical(_segmenter, segmenter);
    _offer = const CutoutOffer$Looking();
    _publish();
    SegmentedStill? found;
    try {
      final still = await picture!.readStill();
      if (!isCurrent()) return;
      if (!_hasTransparency(still)) found = await segmenter.segment(still);
    } on SegmentationFailed catch (error) {
      if (!isCurrent()) return;
      if (error.code == SegmentationFailed.unavailable &&
          segmenter.availability.value is! SegmentationAvailability$Available) {
        // The model went away since: back to waiting for it.
        _offer = const CutoutOffer$None();
        return _followSegmenter();
      }
      // As where nothing is found: the mask is worked by hand.
    } on Object catch (error, stackTrace) {
      // The picture may have gone with whoever had it.
      if (!isCurrent()) return;
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'mpx_editor',
          context: ErrorDescription('while looking for subjects to cut out'),
        ),
      );
    }
    if (!isCurrent()) return;
    if (found != null && found.instances.isNotEmpty) {
      _found = found;
      _offer = CutoutOffer$Ready(found.instances.length);
    }
    stopLooking();
    _publish();
  }

  // More than a stray pixel: one in a thousand.
  static bool _hasTransparency(PixelImage still) {
    final PixelImage(:rgba, :size) = still;
    final most = size.width * size.height ~/ 1000;
    var clear = 0;
    for (var alpha = 3; alpha < rgba.length; alpha += 4) {
      if (rgba[alpha] < 250 && ++clear > most) return true;
    }
    return false;
  }

  // --- Commands ---------------------------------------------------------------

  // Whether a command is taken; one that is ends the picking.
  bool _takesCommand() {
    if (_isDisposed || _cut != null || _stroke != null) return false;
    _pick = null;
    _isSizing = false;
    // A slider that was held is a change done.
    _isOutlining = false;
    _report();
    return true;
  }

  /// Shows the contour of every subject, for one to be tapped. Puts the brush
  /// away. Returns whether it does: see `CutoutState.canPick`.
  bool startPick() {
    if (_isDisposed || !value.canPick) return false;
    _brush = null;
    _pointers.clear();
    _pick = _Pick();
    _publish();
    return true;
  }

  /// Ends the picking with nothing picked. Returns whether there was one.
  bool cancelPick() {
    if (_pick == null) return false;
    _pick = null;
    _publish();
    return true;
  }

  /// Takes [brush] in hand, or puts it away when null.
  void setBrush(MaskMode? brush) {
    if (!_takesCommand()) return;
    _brush = brush;
    _publish();
  }

  /// Sets the size of the brush, 0 to 1. While the user still chooses,
  /// [isDone] is false.
  void setSize(double size, {bool isDone = true}) {
    if (!size.isFinite || !_takesCommand()) return;
    _size = size.clamp(0, 1).toDouble();
    _isSizing = !isDone;
    _publish();
  }

  /// Sets the width of the outline, 0 (none) to 1. Puts the brush away: the
  /// outline does not show while the mask is worked.
  ///
  /// While the user still chooses, [isDone] is false: it shows, but makes no
  /// step of the history yet, and the cutout is not ready.
  void setOutline(double width, {bool isDone = true}) {
    if (!width.isFinite || !_isOutlining && !_takesCommand()) return;
    _isOutlining = !isDone;
    _brush = null;
    final clamped = width.clamp(0, 1).toDouble();
    _put((_part ?? CutoutPart()).copyWith(outline: clamped));
    if (isDone) _report();
    _publish();
  }

  /// Turns the outline on, as wide as the policy says, or off.
  void toggleOutline() =>
      setOutline((_part?.outline ?? 0) == 0 ? policy.outline : 0);

  /// Takes the whole cutout away, the outline too: one step.
  void removeCut() {
    if (_part == null || !_takesCommand()) return;
    _brush = null;
    _put(null);
    _report();
    _publish();
  }

  /// Puts the brush away and ends the picking, when the tool is left. A cut
  /// under way goes on.
  void letGo() {
    if (_isDisposed || _pick == null && _brush == null) return;
    _dropStroke();
    if (_cut == null) _pick = null;
    _brush = null;
    _isSizing = false;
    _publish();
  }

  /// Takes [part] as it is, from a history or a cancelled tool: at once,
  /// without a step, dropping what is going on.
  void restore(CutoutPart? part) {
    _dropStroke();
    _dropCut();
    _pick = null;
    _isSizing = false;
    _isOutlining = false;
    _put(part);
    _reported = _part;
    _publish();
  }

  void _put(CutoutPart? part) =>
      _part = part == null || part.isIdentity ? null : part;

  // --- The canvas -------------------------------------------------------------

  @override
  void viewChanged(CanvasView? view) {
    if (!listEquals(view?.matrix, _view?.matrix)) {
      // What was made so far stays, and the finger does nothing more: it has
      // another place of the picture under it now.
      if (_stroke case final stroke? when view != null) {
        _part = _withStroke(stroke);
        _report();
      }
      _dropStroke();
      _pointers.clear();
      _contours = null;
    }
    _view = view;
    // Nobody sees the rest go.
    if (view == null) {
      _endFade();
      _mouse = null;
    }
    _publish();
  }

  @override
  bool pointerDown(CanvasPointer pointer) {
    final view = _view;
    _follow(pointer);
    if (view == null || !pointer.position.isFinite || pointer.isSecondary) {
      return false;
    }
    if (_pointers.isNotEmpty) {
      // The canvas's, to zoom; it takes the first one away.
      return false;
    }
    if (_cut != null) {
      _pointers[pointer.id] = pointer.position;
      return true;
    }
    if (_pick == null && _brush == null) return false;
    _pointers[pointer.id] = pointer.position;
    if (_pick != null) return true;
    final isWhole = _part?.baseMask == null && (_part?.strokes ?? []).isEmpty;
    // There is nothing to bring back.
    if (_brush == MaskMode.restore && isWhole) return true;
    if ((_part?.strokes.length ?? 0) >= policy.maxStrokes) {
      _publish();
      _tell(const CutoutEvent$Full());
      return true;
    }
    _stroke = _Stroke(
      mode: _brush!,
      size: _width,
      sampler: StrokeSampler(
        start: view.toSource(pointer.position),
        scale: view.scale,
        step: math.min(policy.step, _width * view.scale),
        time: pointer.time,
      ),
    );
    _publish();
    return true;
  }

  @override
  void pointerMove(CanvasPointer pointer) {
    final view = _view;
    _follow(pointer);
    final stroke = _stroke;
    if (stroke == null ||
        view == null ||
        !_pointers.containsKey(pointer.id) ||
        !pointer.position.isFinite) {
      return;
    }
    stroke.sampler.add(view.toSource(pointer.position), time: pointer.time);
    _publish();
  }

  @override
  void pointerUp(CanvasPointer pointer) {
    final start = _pointers.remove(pointer.id);
    final view = _view;
    if (start == null || view == null) return;
    if (_stroke case final stroke?) {
      _part = _withStroke(stroke);
      _stroke = null;
      _report();
      _publish();
    } else if (_pick != null &&
        _cut == null &&
        (pointer.position - start).distance <= _tapReach) {
      _pickAt(view.toSource(start));
    }
  }

  @override
  void pointerCancel(int pointer) {
    if (_pointers.remove(pointer) == null) return;
    _dropStroke();
    _publish();
  }

  @override
  MouseCursor hover(CanvasPointer? pointer) {
    _follow(pointer);
    if (pointer == null || _cut != null) return MouseCursor.defer;
    if (_pick != null) return SystemMouseCursors.click;
    return _brush == null ? MouseCursor.defer : SystemMouseCursors.precise;
  }

  void _follow(CanvasPointer? pointer) {
    _mouse = pointer?.kind == PointerDeviceKind.mouse
        ? pointer!.position
        : null;
    _updateBrushMark();
  }

  void _updateBrushMark() {
    final (mouse, width) = (_mouse, brushWidth);
    _brushMark.value = mouse == null || width == null || _cut != null
        ? null
        : Rect.fromCircle(center: mouse, radius: width / 2);
  }

  // The brush's width in source pixels: the same on screen at every zoom.
  double get _width {
    final view = _view;
    final longest = view == null
        ? math.max(source.width, source.height).toDouble()
        : view.result.longestSide / view.zoom / view.scale;
    return lerpDouble(policy.minSize, policy.maxSize, _size)! * longest;
  }

  void _dropStroke() => _stroke = null;

  CutoutPart _withStroke(_Stroke stroke) {
    final part = _part ?? CutoutPart();
    return part.copyWith(
      strokes: [
        ...part.strokes,
        MaskStroke(
          mode: stroke.mode,
          size: stroke.size,
          path: stroke.sampler.path,
        ),
      ],
    );
  }

  // --- The pick ---------------------------------------------------------------

  void _pickAt(Offset place) {
    final found = _found!;
    final x = (place.dx * found.size.width / source.width).floor();
    final y = (place.dy * found.size.height / source.height).floor();
    final hit = found.instanceAt(x, y);
    final isInside =
        x >= 0 && y >= 0 && x < found.size.width && y < found.size.height;
    if (hit != null) {
      unawaited(_cutOut([hit]));
    } else if (isInside && policy.picksAllBeside) {
      unawaited(_cutOut(found.instances));
    }
  }

  Future<void> _cutOut(List<SegmentedInstance> subjects) async {
    final cut = _cut = _Cut(subjects);
    bool isCurrent() => !_isDisposed && identical(_cut, cut);
    if (reducesMotion || _view == null || policy.dissolve == Duration.zero) {
      cut.fade.complete();
      cut.dissolve = 1;
    }
    _publish();
    _tell(const CutoutEvent$Picked());
    try {
      final (mask, _) = await (_maskOf(subjects), cut.fade.future).wait;
      if (!isCurrent()) return;
      _pick = null;
      _put(CutoutPart(baseMask: mask, outline: _part?.outline ?? 0));
      _report();
      _publish();
      // The cover stays until the picture under it is the cut one.
      await picture!.shown();
      if (!isCurrent()) return;
      _cut = null;
      _publish();
    } on Object catch (error) {
      if (!isCurrent()) return;
      _cut = null;
      _publish();
      _tell(
        CutoutEvent$Failed(
          error is ParallelWaitError<Object?, (AsyncError?, AsyncError?)>
              ? error.errors.$1?.error ?? error
              : error,
        ),
      );
    }
  }

  Future<RecipeAssetId> _maskOf(List<SegmentedInstance> subjects) async {
    for (final MapEntry(key: made, value: mask) in _masks.entries) {
      if (listEquals(made, subjects)) return mask;
    }
    return _masks[subjects] = await picture!.addMask(
      _found!.size,
      subjects,
      policy.edge,
    );
  }

  void _dropCut() {
    final cut = _cut;
    _cut = null;
    if (cut != null && !cut.fade.isCompleted) cut.fade.complete();
  }

  void _endFade() {
    if (_cut case final cut? when !cut.fade.isCompleted) {
      cut.dissolve = 1;
      cut.fade.complete();
    }
  }

  // --- Time -------------------------------------------------------------------

  @override
  ValueListenable<bool> get needsFrames => _needsFrames;

  @override
  void advance(Duration elapsed) {
    if (_isDisposed || elapsed <= Duration.zero) return;
    _pick?.elapsed += elapsed;
    if (_cut case final cut? when !cut.fade.isCompleted) {
      cut.elapsed += elapsed;
      cut.dissolve = cut.elapsed >= policy.dissolve
          ? 1
          : policy.dissolveCurve.transform(
              cut.elapsed.inMicroseconds / policy.dissolve.inMicroseconds,
            );
      if (cut.elapsed >= policy.dissolve) _endFade();
    }
    _publishScene();
  }

  // --- Telling ----------------------------------------------------------------

  CutoutState _buildState() => CutoutState(
    part: _stroke == null ? _part : _withStroke(_stroke!),
    offer: _offer,
    phase: _cut != null
        ? const CutoutPhase$Cutting()
        : _pick != null
        ? const CutoutPhase$Picking()
        : _stroke != null
        ? const CutoutPhase$Stroking()
        : _isOutlining
        ? const CutoutPhase$Outlining()
        : const CutoutPhase$Idle(),
    brush: _brush,
    size: _size,
    isSizing: _isSizing,
  );

  bool _hasStep = false;

  // The part is what a step left: told once the value shows it.
  void _report() {
    if (_part == _reported) return;
    _reported = _part;
    _hasStep = true;
  }

  void _publish() {
    if (_isDisposed) return;
    _publishScene();
    _updateBrushMark();
    _needsFrames.value =
        _pick != null || _cut != null && !_cut!.fade.isCompleted;
    _state.value = _buildState();
    if (_hasStep) {
      _hasStep = false;
      _tell(CutoutEvent$Step(_reported));
    }
  }

  void _publishScene() {
    final view = _view;
    final found = _found;
    final cut = _cut;
    if (view == null || found == null || _pick == null && cut == null) {
      _scene.value = null;
      return;
    }
    final contours = _contours ??= [
      for (final instance in found.instances) _contourOf(instance, found, view),
    ];
    Path? picked;
    if (cut != null) {
      picked = Path();
      for (final (index, instance) in found.instances.indexed) {
        if (cut.subjects.contains(instance)) {
          picked.addPath(contours[index], Offset.zero);
        }
      }
    }
    _scene.value = CutoutScene(
      picture: view.result,
      subjects: contours,
      elapsed: _pick?.elapsed ?? Duration.zero,
      picked: picked,
      dissolve: cut?.dissolve ?? 0,
    );
  }

  final Map<SegmentedInstance, List<List<Offset>>> _traces = Map.identity();

  Path _contourOf(
    SegmentedInstance instance,
    SegmentedStill found,
    CanvasView view,
  ) {
    final x = source.width / found.size.width;
    final y = source.height / found.size.height;
    return CutoutContour.smooth([
      for (final loop in _traces[instance] ??= CutoutContour.trace(instance))
        [
          for (final Offset(:dx, :dy) in loop)
            view.toCanvas(Offset(dx * x, dy * y)),
        ],
    ]);
  }

  void _tell(CutoutEvent event) {
    for (final listener in [..._listeners]) {
      if (_listeners.contains(listener)) listener(event);
    }
  }
}

/// A finger works the mask.
final class _Stroke {
  _Stroke({required this.mode, required this.size, required this.sampler});

  final MaskMode mode;

  /// In source pixels.
  final double size;
  final StrokeSampler sampler;
}

/// The subjects show their contours.
final class _Pick {
  Duration elapsed = Duration.zero;
}

/// Some of them are cut out.
final class _Cut {
  _Cut(this.subjects);

  final List<SegmentedInstance> subjects;

  Duration elapsed = Duration.zero;
  double dissolve = 0;

  /// Ends when the rest is gone.
  final Completer<void> fade = Completer();
}

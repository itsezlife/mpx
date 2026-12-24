import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart';
import 'package:mpx_editor/src/skin/editor_hold.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/editor_motion.dart';
import 'package:mpx_editor/src/skin/editor_tokens.dart';
import 'package:mpx_editor/src/video/video.dart';

/// What an [EditorVideoTrackView] shows and what its fingers do: a timeline,
/// or the choice of a cover. It is asked while painting, so nothing is built
/// for a frame of the video.
abstract interface class EditorVideoTrackSource {
  /// What changes the look, apart from the time.
  Listenable get changes;

  /// The frames.
  ValueListenable<VideoStrip?> get strip;

  /// Where what is kept begins and ends; null where nothing is cut.
  (double, double)? get kept;

  /// Whether the ends can be dragged, and so have handles.
  bool get hasHandles;

  /// Where the play handle is.
  double? get playhead;

  /// Whether the play handle moves by itself.
  bool get isPlaying;

  /// The handles, for screen readers.
  List<EditorTrackHandle> get handles;

  /// Gives the place of the strip.
  void layout(Rect? place, {required double pixelRatio});

  /// A pointer came down; whether it was taken.
  bool pointerDown(int pointer, double x);

  /// It moved.
  void pointerMove(int pointer, double x);

  /// It left.
  void pointerUp(int pointer);
}

/// A handle as a screen reader has it.
@immutable
final class EditorTrackHandle {
  /// Creates the handle.
  const EditorTrackHandle({
    required this.label,
    required this.value,
    required this.valueAfter,
    required this.x,
    required this.onStep,
  });

  /// Its name.
  final String label;

  /// The time it is at.
  final String value;

  /// The time a step forward (1) or back (-1) leads to.
  final String Function(int direction) valueAfter;

  /// Where it is.
  final double? x;

  /// Takes a step.
  final ValueChanged<int> onStep;
}

/// The strip of a video's frames with its handles, from left to right in every
/// language.
class EditorVideoTrackView extends StatefulWidget {
  /// Shows [source].
  const EditorVideoTrackView({
    required this.source,
    required this.look,
    this.tokens,
    super.key,
  });

  /// What there is.
  final EditorVideoTrackSource source;

  /// The look.
  final EditorLook look;

  /// The measures and colours; those of [look] when null.
  final EditorVideoTokens? tokens;

  EditorVideoTokens get _tokens => tokens ?? look.tokens.video;

  @override
  State<EditorVideoTrackView> createState() => _EditorVideoTrackViewState();
}

class _EditorVideoTrackViewState extends State<EditorVideoTrackView>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  late final _TrackClock _clock;

  EditorVideoTrackSource get _source => widget.source;

  // Which view each source has its place from. A window that gets another
  // layout builds the next view before the last one goes.
  static final Expando<_EditorVideoTrackViewState> _views = Expando();

  // The place the source has, or will have after the frame.
  Size? _size;
  int? _held;
  double _pixelRatio = 1;
  bool _isTelling = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _clock = _TrackClock(widget.look.motion);
    _listen(_source);
  }

  void _listen(EditorVideoTrackSource source) {
    source.changes.addListener(_follow);
    source.strip.addListener(_follow);
    // What it has already is there in the first frame.
    _clock.look(source);
  }

  void _unlisten(EditorVideoTrackSource source) {
    source.changes.removeListener(_follow);
    source.strip.removeListener(_follow);
  }

  @override
  void didUpdateWidget(EditorVideoTrackView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget._tokens != widget._tokens) _tell();
    if (oldWidget.source == widget.source) return;
    _unlisten(oldWidget.source);
    _letGo(oldWidget.source);
    _clock.reset();
    _listen(widget.source);
    _tell();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _clock.isStill = MediaQuery.disableAnimationsOf(context);
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    if (pixelRatio == _pixelRatio) return;
    _pixelRatio = pixelRatio;
    _tell();
  }

  @override
  void dispose() {
    _unlisten(_source);
    _letGo(_source);
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  // Taken away under a finger, the handle stays where it is. After the frame:
  // the source calls listeners that may build.
  void _letGo(EditorVideoTrackSource source) {
    final held = _held;
    _held = null;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (held != null) source.pointerUp(held);
      if (_views[source.strip] != this) return;
      _views[source.strip] = null;
      source.layout(null, pixelRatio: 1);
    });
  }

  bool _down(PointerDownEvent event) {
    if (!_source.pointerDown(event.pointer, event.localPosition.dx)) {
      return false;
    }
    _held = event.pointer;
    return true;
  }

  void _up(int pointer) {
    _held = null;
    _source.pointerUp(pointer);
  }

  void _tell() {
    if (_isTelling) return;
    _isTelling = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _isTelling = false;
      final size = _size;
      if (!mounted || size == null) return;
      final EditorVideoTokens(:side, :handle, :top, :strip) = widget._tokens;
      _views[_source.strip] = this;
      _source.layout(
        Rect.fromLTRB(
          side + handle,
          top,
          math.max(side + handle, size.width - side - handle),
          top + strip,
        ),
        pixelRatio: _pixelRatio,
      );
      _follow();
    });
  }

  // The time runs only while something moves.
  void _follow() {
    _clock.look(_source);
    if (_clock.needsFrames(_source) && !_ticker.isActive) {
      unawaited(_ticker.start());
    }
    _clock.repaint();
  }

  void _onTick(Duration elapsed) {
    _clock
      ..now = elapsed
      ..look(_source)
      ..repaint();
    if (_clock.needsFrames(_source)) return;
    _ticker.stop();
    _clock.rest();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      if (size != _size) {
        _size = size;
        _tell();
      }
      final track = RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        gestures: {
          EditorHoldRecognizer:
              GestureRecognizerFactoryWithHandlers<EditorHoldRecognizer>(
                EditorHoldRecognizer.new,
                (recognizer) => recognizer
                  ..onDown = _down
                  ..onMove = _source.pointerMove
                  ..onUp = _up
                  ..onCancel = _up,
              ),
        },
        child: RepaintBoundary(
          child: ListenableBuilder(
            listenable: _source.changes,
            builder: (context, _) => CustomPaint(
              size: Size.infinite,
              painter: _TrackPainter(
                source: _source,
                clock: _clock,
                tokens: widget._tokens,
                handles: _source.handles,
              ),
            ),
          ),
        ),
      );
      return MouseRegion(cursor: widget._tokens.cursor, child: track);
    },
  );
}

/// The time of what moves on a track: the frames that fade in, the play handle
/// that turns round at the end of a loop.
class _TrackClock extends ChangeNotifier {
  _TrackClock(this.motion);

  final EditorMotion motion;

  /// Whether nothing is to move by itself but the play handle.
  bool isStill = false;

  Duration now = Duration.zero;

  // When each frame of the strip came; null for one that is not there.
  List<Duration?> _came = const [];
  VideoStrip? _strip;
  bool _isNew = true;

  double? _playhead;
  (Duration, double)? _turn;

  void reset() {
    _came = const [];
    _strip = null;
    _isNew = true;
    _playhead = null;
    _turn = null;
  }

  // The ticker begins at zero again: all that was on its way is there.
  void rest() {
    now = Duration.zero;
    _turn = null;
    _came = [for (final at in _came) at == null ? null : -motion.stripFrame];
  }

  void repaint() => notifyListeners();

  void look(EditorVideoTrackSource source) {
    final strip = source.strip.value;
    if (!identical(strip, _strip)) {
      final isSame =
          _strip?.window == strip?.window &&
          _came.length == strip?.frames.length;
      _strip = strip;
      _came = [
        for (final (i, frame) in (strip?.frames ?? const []).indexed)
          frame == null
              ? null
              // Frames from before this view do not come again.
              : (isSame ? _came[i] : null) ??
                    (_isNew ? now - motion.stripFrame : now),
      ];
    }
    _isNew = false;
    final x = source.playhead;
    final before = _playhead;
    _playhead = x;
    if (!source.isPlaying) {
      _turn = null;
    } else if (x != null && before != null && x < before - 1 && !isStill) {
      _turn = (now, before);
    }
  }

  bool needsFrames(EditorVideoTrackSource source) =>
      source.isPlaying ||
      _turnShare < 1 ||
      _came.indexed.any((it) => it.$2 != null && shareOf(it.$1) < 1);

  /// How much of frame [index] is there.
  double shareOf(int index) {
    final at = index < _came.length ? _came[index] : null;
    if (at == null) return 0;
    if (isStill) return 1;
    return Curves.easeOutQuint.transform(_share(now - at, motion.stripFrame));
  }

  static double _share(Duration passed, Duration of) => of == Duration.zero
      ? 1
      : (passed.inMicroseconds / of.inMicroseconds).clamp(0, 1);

  double get _turnShare => switch (_turn) {
    (final at, _) => _share(now - at, motion.loopTurn),
    null => 1,
  };

  /// How large the play handle is, and the one it leaves at the loop's end.
  (double, (double, double)?) get playhead => switch (_turn) {
    (_, final end) when _turnShare < 1 => (
      Curves.ease.transform(_turnShare),
      (end, 1 - Curves.ease.transform(_turnShare)),
    ),
    _ => (1, null),
  };
}

class _TrackPainter extends CustomPainter {
  _TrackPainter({
    required this.source,
    required this.clock,
    required this.tokens,
    required this.handles,
  }) : super(repaint: clock);

  final EditorVideoTrackSource source;
  final _TrackClock clock;
  final EditorVideoTokens tokens;
  final List<EditorTrackHandle> handles;

  @override
  void paint(Canvas canvas, Size size) {
    final EditorVideoTokens(:side, :top, :strip, :handle, :radius) = tokens;
    final plate = Rect.fromLTRB(side, top, size.width - side, top + strip);
    if (plate.width <= 2 * handle) return;
    final corners = Radius.circular(radius);
    final frames = tokens.framesUnderHandles
        ? plate
        : Rect.fromLTRB(
            plate.left + handle,
            plate.top,
            plate.right - handle,
            plate.bottom,
          );
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(frames, corners));
    _paintFrames(canvas, plate);
    canvas.restore();

    // Zoomed in, an end may lie beside the strip.
    final kept = switch (source.kept) {
      (final start, final end) => Rect.fromLTRB(
        (start - handle).clamp(plate.left, plate.right),
        plate.top,
        (end + handle).clamp(plate.left, plate.right),
        plate.bottom,
      ),
      null => null,
    };
    if (kept != null) _paintKept(canvas, plate, kept);

    if (source.playhead case final x?) {
      final (from, to) = _reachOfPlayhead(plate);
      final (share, leaving) = clock.playhead;
      _paintPlayhead(canvas, x.clamp(from, to), plate, share);
      if (leaving case (final x, final share)) {
        _paintPlayhead(canvas, x.clamp(from, to), plate, share);
      }
    }
  }

  // Where the middle of the play handle may be.
  (double, double) _reachOfPlayhead(Rect plate) {
    if (!tokens.keepsPlayhead) return (plate.left, plate.right);
    final (start, end) =
        source.kept ??
        (plate.left + tokens.handle, plate.right - tokens.handle);
    final half = tokens.playhead.width / 2;
    // Narrower than the handle is wide, it lies on the start.
    final from = (start + half).clamp(plate.left, plate.right);
    return (from, math.max(from, math.min(end - half, plate.right)));
  }

  void _paintFrames(Canvas canvas, Rect plate) {
    canvas.drawRect(plate, Paint()..color = tokens.empty);
    final frames = source.strip.value?.frames ?? const <ui.Image?>[];
    if (frames.isEmpty) return;
    // The first and the last frame go on under the handles beside them.
    final time = Rect.fromLTRB(
      plate.left + tokens.handle,
      plate.top,
      plate.right - tokens.handle,
      plate.bottom,
    );
    final width = time.width / frames.length;
    for (final (i, frame) in frames.indexed) {
      if (frame == null) continue;
      final cell = Rect.fromLTRB(
        i == 0 ? plate.left : time.left + i * width,
        plate.top,
        i == frames.length - 1 ? plate.right : time.left + (i + 1) * width,
        plate.bottom,
      );
      final scale = math.max(
        cell.width / frame.width,
        cell.height / frame.height,
      );
      canvas.drawImageRect(
        frame,
        Rect.fromCenter(
          center: Offset(frame.width / 2, frame.height / 2),
          width: cell.width / scale,
          height: cell.height / scale,
        ),
        cell,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..isAntiAlias = false
          ..color = Color.fromRGBO(0, 0, 0, clock.shareOf(i)),
      );
    }
  }

  void _paintKept(Canvas canvas, Rect plate, Rect kept) {
    final EditorVideoTokens(:radius, :edge, :handle, :grip) = tokens;
    final corners = Radius.circular(radius);
    final outer = RRect.fromRectAndRadius(kept, corners);
    canvas.drawDRRect(
      RRect.fromRectAndRadius(plate, corners),
      // The frame has the edge between the two; no line of the strip may show
      // there.
      outer.deflate(0.5),
      Paint()..color = tokens.cut,
    );
    final inner = Rect.fromLTRB(
      kept.left + handle,
      kept.top + edge,
      math.max(kept.left + handle, kept.right - handle),
      kept.bottom - edge,
    );
    canvas.drawDRRect(
      outer,
      RRect.fromRectAndRadius(inner, Radius.zero),
      Paint()..color = tokens.frame,
    );
    for (final x in [kept.left + handle / 2, kept.right - handle / 2]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(x, kept.center.dy),
            width: grip.width,
            height: grip.height,
          ),
          Radius.circular(grip.width / 2),
        ),
        Paint()..color = tokens.gripColor,
      );
    }
  }

  void _paintPlayhead(Canvas canvas, double x, Rect plate, double share) {
    if (share == 0) return;
    final place = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(x, plate.center.dy),
        width: tokens.playhead.width,
        height: tokens.playhead.height * share,
      ),
      Radius.circular(tokens.playhead.width / 2),
    );
    canvas
      ..drawRRect(
        place.inflate(tokens.playheadLine),
        Paint()
          ..color = tokens.playheadShade.withValues(
            alpha: tokens.playheadShade.a * share,
          ),
      )
      ..drawRRect(
        place,
        Paint()..color = tokens.frame.withValues(alpha: tokens.frame.a * share),
      );
  }

  @override
  bool shouldRepaint(_TrackPainter oldDelegate) => true;

  @override
  SemanticsBuilderCallback get semanticsBuilder =>
      (size) => [
        for (final (i, handle) in handles.indexed)
          CustomPainterSemantics(
            key: ValueKey(i),
            rect: Rect.fromCenter(
              center: Offset(
                (handle.x ?? 0).clamp(0, size.width),
                tokens.top + tokens.strip / 2,
              ),
              width: 32,
              height: math.max(tokens.strip, 44),
            ),
            properties: SemanticsProperties(
              slider: true,
              label: handle.label,
              value: handle.value,
              increasedValue: handle.valueAfter(1),
              decreasedValue: handle.valueAfter(-1),
              onIncrease: () => handle.onStep(1),
              onDecrease: () => handle.onStep(-1),
              textDirection: TextDirection.ltr,
            ),
          ),
      ];

  @override
  bool shouldRebuildSemantics(_TrackPainter oldDelegate) => true;
}

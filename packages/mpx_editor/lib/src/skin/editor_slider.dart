import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:mpx_editor/src/adjust/adjust.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/editor_tokens.dart';

/// A row with a name, a slider and its number.
///
/// It decides nothing about values: an engine says where the thumb is and
/// what a finger does. One finger holds it at a time. Where a drag starts on
/// the thumb only, the slider has the finger at once and a list around it does
/// not scroll; elsewhere a finger has to go sideways first.
class EditorSlider extends StatefulWidget {
  /// Creates the row.
  const EditorSlider({
    required this.look,
    required this.label,
    required this.number,
    required this.thumbOf,
    required this.onDown,
    required this.onMove,
    required this.onUp,
    required this.onCancel,
    this.largest = 100,
    this.isSigned = false,
    this.grip = AdjustGrip.thumb,
    this.hasReadout = true,
    this.hasSign = true,
    this.isReadout = false,
    this.onDoubleTap,
    this.onStep,
    super.key,
  });

  /// The look.
  final EditorLook look;

  /// The name.
  final String label;

  /// The number it is at.
  final int number;

  /// The number at the end of the slider.
  final int largest;

  /// Where the thumb's centre is on a track.
  final double Function(AdjustTrack track) thumbOf;

  /// A pointer came down at a place of a track. Returns whether it holds the
  /// slider; only then the rest is told of it.
  final bool Function(int pointer, double position, AdjustTrack track) onDown;

  /// The pointer that holds it moved.
  final void Function(int pointer, double position) onMove;

  /// It left the screen.
  final ValueChanged<int> onUp;

  /// It was taken away by something else.
  final ValueChanged<int> onCancel;

  /// Whether the slider goes both ways from 0, which is marked in the middle.
  final bool isSigned;

  /// Where a drag may start.
  final AdjustGrip grip;

  /// Whether the number takes the place of the name while [isReadout]; when
  /// not, both are always there.
  final bool hasReadout;

  /// Whether a number above 0 has a plus before it.
  final bool hasSign;

  /// Whether the number stands in place of the name now.
  final bool isReadout;

  /// A double tap; null when it does nothing, and then no tap waits for a
  /// second one.
  final VoidCallback? onDoubleTap;

  /// A screen reader asks for a tenth of [largest] more (1) or less (-1).
  final ValueChanged<int>? onStep;

  /// The width of the names in a row of [width]: more with a larger text, and
  /// never so much that the slider has no room.
  static double nameWidthOf(
    BuildContext context,
    EditorSliderTokens tokens,
    double width,
  ) => (tokens.name * MediaQuery.textScalerOf(context).scale(1)).clamp(
    tokens.name,
    math.max(tokens.name, width * 0.36),
  );

  @override
  State<EditorSlider> createState() => _EditorSliderState();
}

class _EditorSliderState extends State<EditorSlider> {
  // A drag that waits its turn is told without its pointer's number; this one
  // is no real pointer's.
  static const int _drag = -1;

  late AdjustTrack _track;
  bool _isDragged = false;
  int? _held;

  // Where the finger does not say by its place alone that it wants the slider.
  bool _takesAtOnce(PointerDownEvent event) =>
      widget.grip == AdjustGrip.thumb || event.kind == PointerDeviceKind.mouse;

  bool _down(PointerDownEvent event) {
    if (_isDragged || !_takesAtOnce(event)) return false;
    if (!widget.onDown(event.pointer, event.localPosition.dx, _track)) {
      return false;
    }
    _held = event.pointer;
    return true;
  }

  void _letGo(int pointer, ValueChanged<int> end) {
    _held = null;
    end(pointer);
  }

  void _start(double position) =>
      _isDragged = widget.onDown(_drag, position, _track);

  void _end(ValueChanged<int> end) {
    if (!_isDragged) return;
    _isDragged = false;
    end(_drag);
  }

  // Taken away under a finger, as by a window that gets another layout, it
  // lets go where it is. Not at once: what listens may not be built now.
  @override
  void dispose() {
    final pointer = _isDragged ? _drag : _held;
    if (pointer != null) scheduleMicrotask(() => widget.onUp(pointer));
    super.dispose();
  }

  String? _afterStep(int direction) {
    if (widget.onStep == null) return null;
    final EditorSlider(:number, :largest, :isSigned) = widget;
    final after = number + direction * (largest / 10).round();
    return '${after.clamp(isSigned ? -largest : 0, largest)}';
  }

  Map<Type, GestureRecognizerFactory> get _gestures => {
    _HoldRecognizer: GestureRecognizerFactoryWithHandlers<_HoldRecognizer>(
      _HoldRecognizer.new,
      (recognizer) => recognizer
        ..onDown = _down
        ..onMove = ((pointer, position) => widget.onMove(pointer, position))
        ..onUp = ((pointer) => _letGo(pointer, widget.onUp))
        ..onCancel = ((pointer) => _letGo(pointer, widget.onCancel)),
    ),
    if (widget.grip != AdjustGrip.thumb)
      HorizontalDragGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<HorizontalDragGestureRecognizer>(
            () => HorizontalDragGestureRecognizer(
              supportedDevices: {...PointerDeviceKind.values}
                ..remove(PointerDeviceKind.mouse)
                ..remove(PointerDeviceKind.trackpad),
            ),
            (recognizer) => recognizer
              ..onStart = ((details) => _start(details.localPosition.dx))
              ..onUpdate = (details) {
                if (_isDragged) {
                  widget.onMove(_drag, details.localPosition.dx);
                }
              }
              ..onEnd = ((_) => _end(widget.onUp))
              ..onCancel = (() => _end(widget.onCancel)),
          ),
    if (widget.grip == AdjustGrip.jump)
      TapGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
            TapGestureRecognizer.new,
            (recognizer) => recognizer.onTapUp = (details) {
              if (_isDragged) return;
              _start(details.localPosition.dx);
              _end(widget.onUp);
            },
          ),
    if (widget.onDoubleTap case final onDoubleTap?)
      DoubleTapGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<DoubleTapGestureRecognizer>(
            DoubleTapGestureRecognizer.new,
            (recognizer) => recognizer.onDoubleTap = onDoubleTap,
          ),
  };

  @override
  Widget build(BuildContext context) {
    final tokens = widget.look.tokens.slider;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final text = MediaQuery.textScalerOf(context).scale(1);
    return Semantics(
      slider: true,
      label: widget.label,
      value: '${widget.number}',
      increasedValue: _afterStep(1),
      decreasedValue: _afterStep(-1),
      onIncrease: widget.onStep == null ? null : () => widget.onStep!(1),
      onDecrease: widget.onStep == null ? null : () => widget.onStep!(-1),
      excludeSemantics: true,
      child: SizedBox(
        height: tokens.extent,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final name = EditorSlider.nameWidthOf(context, tokens, width);
            final number = widget.hasReadout
                ? 0.0
                : tokens.number * text.clamp(1.0, 1.5);
            final start = name + tokens.gap + tokens.thumb / 2;
            final end = width - tokens.end - number - tokens.thumb / 2;
            _track = AdjustTrack(
              start: isRtl ? width - start : start,
              end: isRtl ? width - end : end,
              thumb: tokens.thumb,
            );
            return RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              gestures: _gestures,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  PositionedDirectional(
                    start: 0,
                    top: 0,
                    bottom: 0,
                    width: name,
                    child: _Name(slider: widget),
                  ),
                  CustomPaint(
                    painter: EditorSliderPainter(
                      track: _track,
                      thumb: widget.thumbOf(_track),
                      isSigned: widget.isSigned,
                      line: tokens.line,
                      trackColor: tokens.track,
                      activeColor: tokens.active,
                    ),
                  ),
                  if (!widget.hasReadout)
                    PositionedDirectional(
                      end: 16,
                      top: 0,
                      bottom: 0,
                      width: number + tokens.end - 32,
                      child: _Number(
                        slider: widget,
                        color: widget.look.tokens.foreground,
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The name, or the number in its place: the one fades as the other comes.
class _Name extends StatelessWidget {
  const _Name({required this.slider});

  final EditorSlider slider;

  @override
  Widget build(BuildContext context) {
    final EditorSlider(:look, :label, :hasReadout, :isReadout) = slider;
    Widget shown({required bool isShown, required Widget child}) =>
        AnimatedOpacity(
          opacity: isShown ? 1 : 0,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : look.motion.readout,
          curve: look.motion.readoutCurve,
          child: child,
        );
    return Stack(
      fit: StackFit.expand,
      children: [
        shown(
          isShown: !hasReadout || !isReadout,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 6),
            child: EditorWord(
              label,
              alignment: AlignmentDirectional.centerEnd,
              style: look.tokens.small.copyWith(color: look.tokens.foreground),
            ),
          ),
        ),
        if (hasReadout)
          shown(
            isShown: isReadout,
            child: _Number(slider: slider, color: look.tokens.accent),
          ),
      ],
    );
  }
}

class _Number extends StatelessWidget {
  const _Number({required this.slider, required this.color});

  final EditorSlider slider;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final number = slider.number;
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      // The sign stands before the number in every language.
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: EditorWord(
          number > 0 && slider.hasSign ? '+$number' : '$number',
          alignment: Alignment.center,
          style: slider.look.tokens.small.copyWith(
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

/// Draws the line of a slider, the part of it from 0 and the thumb, along a
/// level [track] in the middle of its height.
class EditorSliderPainter extends CustomPainter {
  /// Creates the painter.
  const EditorSliderPainter({
    required this.track,
    required this.thumb,
    required this.isSigned,
    required this.line,
    required this.trackColor,
    required this.activeColor,
  });

  /// Where the line lies.
  final AdjustTrack track;

  /// The thumb's centre.
  final double thumb;

  /// Whether 0 is in the middle, with a mark.
  final bool isSigned;

  /// How thick the line is.
  final double line;

  /// The line.
  final Color trackColor;

  /// The part from 0, the mark and the thumb.
  final Color activeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final radius = track.thumb / 2;
    final zero = isSigned ? (track.start + track.end) / 2 : track.start;
    Rect part(double from, double to) => Rect.fromLTRB(
      math.min(from, to),
      y - line / 2,
      math.max(from, to),
      y + line / 2,
    );
    final active = Path()
      ..addRect(part(zero, thumb))
      ..addOval(Rect.fromCircle(center: Offset(thumb, y), radius: radius));
    if (isSigned) {
      active.addRect(
        Rect.fromCenter(center: Offset(zero, y), width: 1, height: 2 * radius),
      );
    }
    canvas
      ..drawRect(part(track.start, track.end), Paint()..color = trackColor)
      ..drawPath(active, Paint()..color = activeColor);
  }

  @override
  bool shouldRepaint(EditorSliderPainter oldDelegate) =>
      oldDelegate.track != track ||
      oldDelegate.thumb != thumb ||
      oldDelegate.isSigned != isSigned ||
      oldDelegate.line != line ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.activeColor != activeColor;
}

/// Holds a pointer from the moment it comes down, when it is taken.
class _HoldRecognizer extends OneSequenceGestureRecognizer {
  bool Function(PointerDownEvent event)? onDown;
  void Function(int pointer, double position)? onMove;
  ValueChanged<int>? onUp;
  ValueChanged<int>? onCancel;

  int? _held;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_held != null || !(onDown?.call(event) ?? false)) return;
    super.addAllowedPointer(event);
    _held = event.pointer;
    resolve(GestureDisposition.accepted);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _held) return;
    switch (event) {
      case PointerMoveEvent():
        onMove?.call(event.pointer, event.localPosition.dx);
      case PointerUpEvent():
        _held = null;
        onUp?.call(event.pointer);
      case PointerCancelEvent():
        _held = null;
        onCancel?.call(event.pointer);
    }
    stopTrackingIfPointerNoLongerDown(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'hold';
}

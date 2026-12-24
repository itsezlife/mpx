import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpx_editor/src/skin/draw/draw_actions.dart';
import 'package:mpx_editor/src/skin/draw/draw_look.dart';

/// The size of the brush or the text: a line at the left edge that opens
/// under a finger. The finger moves the knob by as much as it moves, and the
/// brush is shown over the picture meanwhile.
class EditorDrawSize extends StatefulWidget {
  /// The control on [actions].
  const EditorDrawSize({required this.actions, required this.look, super.key});

  /// What it sets.
  final EditorDrawActions actions;

  /// The look.
  final EditorDrawLook look;

  @override
  State<EditorDrawSize> createState() => _EditorDrawSizeState();
}

class _EditorDrawSizeState extends State<EditorDrawSize>
    with SingleTickerProviderStateMixin {
  // Lower than this it is no use.
  static const double _least = 72;
  static const double _step = 0.1;

  late final AnimationController _open;
  // Where the finger is, not where the size stopped at an end.
  double? _dragged;

  // Not where it is first used: there may be no size to show until the end.
  @override
  void initState() {
    super.initState();
    _open = AnimationController(vsync: this);
  }

  @override
  void dispose() {
    // Taken away under a finger the size stays. Not at once: what listens may
    // not be built now.
    if (_dragged case final dragged?) {
      final actions = widget.actions;
      scheduleMicrotask(() {
        if (!actions.surface.isOver) actions.setSize(dragged);
      });
    }
    _open.dispose();
    super.dispose();
  }

  void _run({required bool isOpen}) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : widget.look.tokens.sizeOpens;
    (isOpen ? _open.animateTo : _open.animateBack)(
      isOpen ? 1 : 0,
      duration: duration,
      curve: widget.look.tokens.curve,
    );
  }

  void _start() {
    _dragged = widget.actions.size;
    _run(isOpen: true);
  }

  void _move(double by) {
    final dragged = _dragged;
    if (dragged == null) return;
    _dragged = dragged - by;
    widget.actions.setSize(_dragged!, isDone: false);
  }

  void _end() {
    final dragged = _dragged;
    if (dragged == null) return;
    _dragged = null;
    _run(isOpen: false);
    widget.actions.setSize(dragged);
  }

  // A tap, or a touch another gesture took: nothing was set.
  void _drop() {
    if (_dragged == null) return;
    _dragged = null;
    _run(isOpen: false);
  }

  static String _percent(double size) => '${(size * 100).round()}%';

  @override
  Widget build(BuildContext context) {
    final EditorDrawSize(:actions, look: EditorDrawLook(:tokens, :labels)) =
        widget;
    final canvas = actions.surface.canvas;
    if (canvas == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([actions.changes, canvas.view]),
      builder: (context, _) {
        final size = actions.size;
        final view = canvas.view.value;
        if (size == null || view == null) return const SizedBox.shrink();
        final height = math.min(
          view.size.height * tokens.sizeShare,
          view.area.height - 16,
        );
        if (height < _least) return const SizedBox.shrink();
        return Stack(
          children: [
            if (actions.brushWidth case final width?)
              Positioned.fromRect(
                rect: Rect.fromCenter(
                  center: view.area.center,
                  width: width,
                  height: width,
                ),
                child: IgnorePointer(
                  child: FadeTransition(
                    opacity: _open,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: tokens.sizeKnob,
                        boxShadow: [
                          BoxShadow(
                            color: tokens.sizeShadow,
                            blurRadius: 4,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            // On the left in every language, out of the way of the hand that
            // draws.
            Positioned(
              // The drag goes on when the brush comes or goes.
              key: const ValueKey('size'),
              left: view.area.left,
              top: view.area.center.dy - height / 2,
              width: tokens.sizeWidth,
              height: height,
              child: Semantics(
                slider: true,
                label: labels.size,
                value: _percent(size),
                increasedValue: _percent(math.min(1, size + _step)),
                decreasedValue: _percent(math.max(0, size - _step)),
                onIncrease: () => actions.setSize(size + _step),
                onDecrease: () => actions.setSize(size - _step),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onVerticalDragDown: (_) => _start(),
                  onVerticalDragUpdate: (details) =>
                      _move(details.delta.dy / (height - tokens.sizeWidth)),
                  onVerticalDragEnd: (_) => _end(),
                  onVerticalDragCancel: _drop,
                  child: CustomPaint(
                    painter: _SizePainter(_open, size: size, tokens: tokens),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SizePainter extends CustomPainter {
  _SizePainter(this.open, {required this.size, required this.tokens})
    : super(repaint: open);

  // Half the line's width at rest, and open at its two ends.
  static const double _rest = 3;
  static const double _top = 16;
  static const double _bottom = 3;
  static const double _knob = 12;
  static const double _leastKnob = 4.5;

  final Animation<double> open;
  final double size;
  final EditorDrawTokens tokens;

  @override
  void paint(Canvas canvas, Size box) {
    final share = open.value;
    final top = _rest + (_top - _rest) * share;
    final bottom = _rest + (_bottom - _rest) * share;
    // At rest the middle of the line is a little beside the edge.
    final x = box.width / 2 + share * box.width;
    final track = Path()
      ..moveTo(x - top, top)
      ..arcToPoint(Offset(x + top, top), radius: Radius.circular(top))
      ..lineTo(x + bottom, box.height - bottom)
      ..arcToPoint(
        Offset(x - bottom, box.height - bottom),
        radius: Radius.circular(bottom),
      )
      ..close();
    final knob =
        _knob + (_leastKnob + (_top - _leastKnob) * size - _knob) * share;
    final y = _top + (box.height - 2 * _top) * (1 - size);
    canvas
      ..drawPath(
        track,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = tokens.sizeShadow.withValues(alpha: tokens.sizeShadow.a / 2)
          ..maskFilter = const MaskFilter.blur(BlurStyle.outer, 2),
      )
      ..drawPath(track, Paint()..color = tokens.sizeTrack)
      ..drawCircle(
        Offset(x, y + 2),
        knob,
        Paint()
          ..color = tokens.sizeShadow
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
      )
      ..drawCircle(Offset(x, y), knob, Paint()..color = tokens.sizeKnob);
  }

  @override
  bool shouldRepaint(_SizePainter oldDelegate) =>
      oldDelegate.size != size || oldDelegate.tokens != tokens;
}

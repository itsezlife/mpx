import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpx_editor/src/skin/draw/draw_actions.dart';
import 'package:mpx_editor/src/skin/draw/draw_look.dart';
import 'package:mpx_editor/src/skin/draw/draw_size_controller.dart';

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
  late final EditorDrawSizeController _size = EditorDrawSizeController(
    widget.actions,
  )..addListener(_run);
  late final AnimationController _open;
  bool _isOpen = false;

  // Not where it is first used: there may be no size to show until the end.
  @override
  void initState() {
    super.initState();
    _open = AnimationController(vsync: this);
  }

  @override
  void didUpdateWidget(EditorDrawSize oldWidget) {
    super.didUpdateWidget(oldWidget);
    _size.actions = widget.actions;
  }

  @override
  void dispose() {
    _size.dispose();
    _open.dispose();
    super.dispose();
  }

  void _run() {
    if (_isOpen == _size.isOpen) return;
    _isOpen = _size.isOpen;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : widget.look.tokens.sizeOpens;
    (_isOpen ? _open.animateTo : _open.animateBack)(
      _isOpen ? 1 : 0,
      duration: duration,
      curve: widget.look.tokens.curve,
    );
  }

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
        if (height < tokens.sizeLeast) return const SizedBox.shrink();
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
              child: EditorDrawSizeSemantics(
                actions: actions,
                size: size,
                label: labels.size,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onVerticalDragDown: (_) => _size.hold(),
                  onVerticalDragUpdate: (details) => _size.moveBy(
                    -details.delta.dy / (height - tokens.sizeWidth),
                  ),
                  onVerticalDragEnd: (_) => _size.letGo(),
                  onVerticalDragCancel: _size.drop,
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

  final Animation<double> open;
  final double size;
  final EditorDrawTokens tokens;

  @override
  void paint(Canvas canvas, Size box) {
    final share = open.value;
    final EditorDrawTokens(
      :sizeRest,
      :sizeTop,
      :sizeBottom,
      :sizeRestKnob,
      :sizeLeastKnob,
    ) = tokens;
    final top = sizeRest + (sizeTop - sizeRest) * share;
    final bottom = sizeRest + (sizeBottom - sizeRest) * share;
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
        sizeRestKnob +
        (sizeLeastKnob + (sizeTop - sizeLeastKnob) * size - sizeRestKnob) *
            share;
    final y = sizeTop + (box.height - 2 * sizeTop) * (1 - size);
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

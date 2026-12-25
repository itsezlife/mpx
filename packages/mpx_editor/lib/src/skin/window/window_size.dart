import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpx_editor/src/skin/draw/draw_actions.dart';
import 'package:mpx_editor/src/skin/draw/draw_size_controller.dart';
import 'package:mpx_editor/src/skin/window/window_size_tokens.dart';

/// The size of the brush or the text in a window: a line at the left edge that
/// opens under the pointer. A press puts the knob where the pointer is.
class EditorWindowDrawSize extends StatefulWidget {
  /// The control on [actions].
  const EditorWindowDrawSize({
    required this.actions,
    required this.label,
    this.tokens = const EditorWindowSizeTokens(),
    super.key,
  });

  /// What it sets.
  final EditorDrawActions actions;

  /// What screen readers say.
  final String label;

  /// The look.
  final EditorWindowSizeTokens tokens;

  @override
  State<EditorWindowDrawSize> createState() => _EditorWindowDrawSizeState();
}

class _EditorWindowDrawSizeState extends State<EditorWindowDrawSize>
    with SingleTickerProviderStateMixin {
  late final EditorDrawSizeController _size = EditorDrawSizeController(
    widget.actions,
  )..addListener(_run);
  late final AnimationController _open;
  bool _isOpen = false;
  // How many of the places that open it the pointer is over.
  int _over = 0;

  // Not where it is first used: there may be no size to show until the end.
  @override
  void initState() {
    super.initState();
    _open = AnimationController(vsync: this);
  }

  @override
  void didUpdateWidget(EditorWindowDrawSize oldWidget) {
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
    // The knob is with the pointer at once while it is held.
    setState(() {});
    if (_isOpen == _size.isOpen) return;
    _isOpen = _size.isOpen;
    final to = _isOpen ? 1.0 : 0.0;
    _open.animateTo(
      to,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : widget.tokens.opens * (to - _open.value).abs(),
      curve: widget.tokens.curve,
    );
  }

  // A pointer with a button down draws, or holds this already.
  void _near(PointerEvent event) {
    if (!event.down) _size.isNear = true;
  }

  // From one place to the next it is out of all of them for a moment.
  void _leave() {
    _over--;
    scheduleMicrotask(() {
      if (mounted && _over == 0) _size.isNear = false;
    });
  }

  Widget _place({Widget? child}) => MouseRegion(
    opaque: child != null,
    cursor: child == null ? MouseCursor.defer : SystemMouseCursors.basic,
    hitTestBehavior: child == null
        ? HitTestBehavior.translucent
        : HitTestBehavior.deferToChild,
    onEnter: (event) {
      _over++;
      _near(event);
    },
    onHover: _near,
    onExit: (_) => _leave(),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final EditorWindowDrawSize(:actions, :label, :tokens) = widget;
    final canvas = actions.surface.canvas;
    if (canvas == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([actions.changes, canvas.view]),
      builder: (context, _) {
        final size = actions.size;
        final view = canvas.view.value;
        if (size == null || view == null) return const SizedBox.shrink();
        final length = math.min(tokens.length, view.area.height);
        if (length < tokens.leastLength) return const SizedBox.shrink();
        // The knob at the largest size is within the line.
        double sizeAt(double y) => 1 - _Line.shareAt(y, length, tokens);
        final box = Size(
          tokens.centre + tokens.mostKnob / 2 + tokens.reach,
          length,
        );
        final line = Offset(0, view.area.center.dy - length / 2) & box;
        return Stack(
          children: [
            // On the left in every language, out of the way of the hand that
            // draws.
            Positioned(
              left: 0,
              top: view.area.top,
              width: tokens.near,
              height: view.area.height,
              child: _place(),
            ),
            Positioned.fromRect(rect: line, child: _place()),
            Positioned.fromRect(
              key: const ValueKey('size'),
              rect: line,
              child: _place(
                child: EditorDrawSizeSemantics(
                  actions: actions,
                  size: size,
                  label: label,
                  child: GestureDetector(
                    excludeFromSemantics: true,
                    onPanDown: (details) =>
                        _size.hold(at: sizeAt(details.localPosition.dy)),
                    onPanUpdate: (details) =>
                        _size.moveTo(sizeAt(details.localPosition.dy)),
                    onPanEnd: (_) => _size.letGo(),
                    onPanCancel: _size.letGo,
                    child: TweenAnimationBuilder(
                      tween: Tween<double>(end: size),
                      duration:
                          _size.isHeld ||
                              MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : tokens.glides,
                      curve: tokens.curve,
                      builder: (context, size, _) => CustomPaint(
                        size: box,
                        painter: _LinePainter(
                          _open,
                          box: box,
                          size: size,
                          tokens: tokens,
                        ),
                      ),
                    ),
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

/// Where the line and its knob are, [open] of the way and at [size].
class _Line {
  _Line(
    Size box, {
    required double open,
    required double size,
    required EditorWindowSizeTokens tokens,
  }) : knob = Offset(tokens.centre * open, _knobAt(size, box.height, tokens)),
       radius =
           (tokens.leastKnob + (tokens.mostKnob - tokens.leastKnob) * size) / 2,
       track = _trackOf(
         tokens.centre * open,
         top: (tokens.restTop + (tokens.top - tokens.restTop) * open) / 2,
         bottom:
             (tokens.restBottom + (tokens.bottom - tokens.restBottom) * open) /
             2,
         height: box.height,
       );

  final Path track;
  final Offset knob;
  final double radius;

  static double _knobAt(
    double size,
    double height,
    EditorWindowSizeTokens tokens,
  ) {
    final from = tokens.mostKnob / 2;
    return from + (height - tokens.bottom / 2 - from) * (1 - size);
  }

  /// How far down the way of the knob [y] is.
  static double shareAt(
    double y,
    double height,
    EditorWindowSizeTokens tokens,
  ) {
    final from = tokens.mostKnob / 2;
    return ((y - from) / (height - tokens.bottom / 2 - from)).clamp(0, 1);
  }

  static Path _trackOf(
    double x, {
    required double top,
    required double bottom,
    required double height,
  }) => Path()
    ..moveTo(x - top, top)
    ..arcToPoint(Offset(x + top, top), radius: Radius.circular(top))
    ..lineTo(x + bottom, height - bottom)
    ..arcToPoint(
      Offset(x - bottom, height - bottom),
      radius: Radius.circular(bottom),
    )
    ..close();
}

class _LinePainter extends CustomPainter {
  _LinePainter(
    this.open, {
    required this.box,
    required this.size,
    required this.tokens,
  }) : super(repaint: open);

  final Animation<double> open;
  final Size box;
  final double size;
  final EditorWindowSizeTokens tokens;

  _Line get _line => _Line(box, open: open.value, size: size, tokens: tokens);

  @override
  void paint(Canvas canvas, Size _) {
    final line = _line;
    canvas
      ..drawPath(
        line.track,
        Paint()
          ..color = Color.lerp(tokens.track, tokens.trackOpen, open.value)!,
      )
      ..drawCircle(line.knob, line.radius, Paint()..color = tokens.knob);
  }

  @override
  bool hitTest(Offset position) {
    final line = _line;
    final reach = tokens.reach;
    return (position - line.knob).distance <= line.radius + reach ||
        // The line is as good as its middle to a pointer beside it.
        line.track.contains(position) ||
        line.track.contains(position - Offset(reach, 0)) ||
        line.track.contains(position + Offset(reach, 0));
  }

  @override
  bool shouldRepaint(_LinePainter oldDelegate) =>
      oldDelegate.box != box ||
      oldDelegate.size != size ||
      oldDelegate.tokens != tokens;
}

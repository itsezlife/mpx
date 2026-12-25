import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/color/color_labels.dart';
import 'package:mpx_editor/src/color/color_samples.dart';
import 'package:mpx_editor/src/color/color_space.dart';
import 'package:mpx_editor/src/color/eyedropper_controller.dart';

/// Takes a colour from the picture: a loupe with the pixels under a finger, in
/// a ring of the colour that would be taken.
///
/// Put it over the canvas, exactly as large, for as long as it is needed
/// (`EditCanvas.overlay`); it keeps every pointer from what is under it.
class Eyedropper extends StatefulWidget {
  /// Reads [samples], which cover all of the widget.
  const Eyedropper({
    required this.samples,
    required this.onDone,
    this.manner = EyedropperManner.underFinger,
    this.labels = const ColorLabels(),
    super.key,
  });

  /// The picture as it is seen.
  final ColorSamples samples;

  /// Called once with the colour; with null when the finger was taken away, or
  /// the picture under the loupe is no longer where it was.
  final ValueChanged<EditColor?> onDone;

  /// How the loupe follows a finger.
  final EyedropperManner manner;

  /// The words.
  final ColorLabels labels;

  @override
  State<Eyedropper> createState() => _EyedropperState();
}

class _EyedropperState extends State<Eyedropper>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shown = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 150),
  );
  EyedropperController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _shown.value = 1;
    } else {
      _shown.forward();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    _shown.dispose();
    super.dispose();
  }

  EyedropperController _controllerFor(Size size) {
    final controller = _controller;
    if (controller == null) {
      return _controller = EyedropperController(
        samples: widget.samples,
        size: size,
        manner: widget.manner,
        onDone: (color) {
          if (mounted) widget.onDone(color);
        },
      );
    }
    if (controller.size != size) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) controller.cancel();
      });
    }
    return controller;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.biggest.isEmpty) return const SizedBox.shrink();
      final controller = _controllerFor(constraints.biggest);
      return Semantics(
        label: widget.labels.eyedropper,
        child: MouseRegion(
          cursor: SystemMouseCursors.none,
          onHover: (event) => controller.hover(event.localPosition),
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (event) => controller.pointerDown(
              event.pointer,
              event.localPosition,
              kind: event.kind,
            ),
            onPointerMove: (event) =>
                controller.pointerMove(event.pointer, event.localPosition),
            onPointerUp: (event) => controller.pointerUp(event.pointer),
            onPointerCancel: (event) => controller.pointerCancel(event.pointer),
            child: CustomPaint(
              size: Size.infinite,
              painter: _LoupePainter(
                controller: controller,
                shown: CurvedAnimation(
                  parent: _shown,
                  curve: Curves.easeOutCubic,
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _LoupePainter extends CustomPainter {
  _LoupePainter({required this.controller, required this.shown})
    : super(repaint: Listenable.merge([controller, shown]));

  final EyedropperController controller;
  final Animation<double> shown;

  /// The loupe's size, as a part of the shorter side it lies over.
  static const double _radius = 0.2;
  static const double _largest = 90;

  /// How many pixels it shows across: odd, for one to be in the middle.
  static const int _across = 11;
  static const double _ring = 12;
  static const double _rim = 4;

  static const Color _white = Color(0xFFFFFFFF);
  // Over colours too light for white lines.
  static const double _bright = 0.9;

  @override
  void paint(Canvas canvas, Size size) {
    final EyedropperState(:position, :x, :y, :color) = controller.value;
    final radius = (size.shortestSide * _radius).clamp(40.0, _largest);
    final isBright = color.brightness > _bright;
    final cell = radius * 2 / _across;
    canvas
      ..save()
      ..translate(position.dx, position.dy)
      ..scale(0.5 + shown.value / 2);

    final glass = Rect.fromCircle(center: Offset.zero, radius: radius);
    canvas
      ..drawShadow(
        Path()..addOval(glass.inflate(_ring + _rim)),
        const Color(0xFF000000),
        4,
        false,
      )
      ..drawCircle(
        Offset.zero,
        radius + _ring + _rim,
        Paint()..color = isBright ? const Color(0xFF999999) : _white,
      )
      ..drawCircle(
        Offset.zero,
        radius + _ring,
        Paint()..color = Color(color.argb),
      )
      ..save()
      ..clipPath(Path()..addOval(glass));
    const half = _across ~/ 2;
    Rect cellAt(int column, int row) => Rect.fromCenter(
      center: Offset(column * cell, row * cell),
      width: cell,
      height: cell,
    );
    final fill = Paint();
    for (var row = -half; row <= half; row++) {
      for (var column = -half; column <= half; column++) {
        canvas.drawRect(
          // The next one covers the seam.
          cellAt(column, row).inflate(0.25),
          fill..color = Color(controller.samples.at(x + column, y + row).argb),
        );
      }
    }
    final line = Paint()
      ..strokeWidth = 1
      ..color = isBright ? const Color(0x99505050) : const Color(0x99FFFFFF);
    for (var i = -half; i <= half + 1; i++) {
      final at = (i - 0.5) * cell;
      canvas
        ..drawLine(Offset(at, -radius), Offset(at, radius), line)
        ..drawLine(Offset(-radius, at), Offset(radius, at), line);
    }
    canvas
      ..restore()
      ..drawRect(
        cellAt(0, 0),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = isBright ? const Color(0xFF505050) : _white,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_LoupePainter oldDelegate) =>
      oldDelegate.controller != controller;
}

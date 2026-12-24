import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/crop/crop.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/editor_tokens.dart';

/// The wheel that turns the crop freely, seen from its edge: a drag to the
/// left turns clockwise, in every language. Without a wheel for the item only
/// what is beside it is there.
///
/// It ticks in the hand at every notch, and stronger at the ends.
class EditorCropWheel extends StatefulWidget {
  /// Creates the wheel of [crop].
  const EditorCropWheel({
    required this.crop,
    required this.look,
    this.start,
    this.end,
    super.key,
  });

  /// The crop.
  final CropController crop;

  /// The look.
  final EditorLook look;

  /// The button before it, as wide as `EditorWheelTokens.side`.
  final Widget? start;

  /// The button after it.
  final Widget? end;

  @override
  State<EditorCropWheel> createState() => _EditorCropWheelState();
}

class _EditorCropWheelState extends State<EditorCropWheel> {
  bool _isHeld = false;

  void _start() {
    _isHeld = true;
    widget.crop.startWheel();
  }

  void _end() {
    _isHeld = false;
    widget.crop.endWheel();
  }

  @override
  void initState() {
    super.initState();
    widget.crop.addEventListener(_onEvent);
  }

  @override
  void didUpdateWidget(EditorCropWheel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.crop == widget.crop) return;
    oldWidget.crop.removeEventListener(_onEvent);
    widget.crop.addEventListener(_onEvent);
  }

  @override
  void dispose() {
    final crop = widget.crop..removeEventListener(_onEvent);
    // Taken away under a finger it stops where it is. Not at once: what
    // listens may not be built now.
    if (_isHeld) scheduleMicrotask(crop.endWheel);
    super.dispose();
  }

  void _onEvent(CropEvent event) {
    if (event case CropEvent$Notch(:final isEnd)) {
      unawaited(
        isEnd ? HapticFeedback.mediumImpact() : HapticFeedback.selectionClick(),
      );
    }
  }

  double _after(double degrees) {
    final range = widget.crop.policy.wheel.range;
    return (widget.crop.value.angle.degrees + degrees).clamp(-range, range);
  }

  void _step(double degrees) =>
      widget.crop.setAngle(EditAngle.degrees(_after(degrees)));

  static String _numberOf(double degrees) {
    final text = degrees.toStringAsFixed(1);
    return '${text == '-0.0' ? '0.0' : text}°';
  }

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens, :labels) = widget.look;
    final crop = widget.crop;
    final wheel = tokens.wheel;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: wheel.maxWidth),
        child: Row(
          children: [
            SizedBox(width: wheel.side, child: widget.start),
            Expanded(
              child: !crop.hasWheel
                  ? const SizedBox.shrink()
                  : ListenableBuilder(
                      listenable: Listenable.merge([crop, crop.scene]),
                      builder: (context, _) {
                        final degrees =
                            crop.scene.value?.angle ?? crop.value.angle.degrees;
                        return Semantics(
                          slider: true,
                          label: labels.wheel,
                          value: _numberOf(crop.value.angle.degrees),
                          increasedValue: _numberOf(_after(1)),
                          decreasedValue: _numberOf(_after(-1)),
                          onIncrease: () => _step(1),
                          onDecrease: () => _step(-1),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            excludeFromSemantics: true,
                            dragStartBehavior: DragStartBehavior.down,
                            onHorizontalDragStart: (_) => _start(),
                            onHorizontalDragUpdate: (details) =>
                                crop.moveWheel(details.delta.dx),
                            onHorizontalDragEnd: (_) => _end(),
                            onHorizontalDragCancel: _end,
                            child: CustomPaint(
                              size: Size(double.infinity, wheel.extent),
                              painter: _WheelPainter(
                                degrees: degrees,
                                text: _numberOf(degrees),
                                style: DefaultTextStyle.of(context).style
                                    .merge(wheel.label)
                                    .copyWith(color: wheel.tick),
                                scaler: MediaQuery.textScalerOf(context),
                                tokens: wheel,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            SizedBox(width: wheel.side, child: widget.end),
          ],
        ),
      ),
    );
  }
}

class _WheelPainter extends CustomPainter {
  const _WheelPainter({
    required this.degrees,
    required this.text,
    required this.style,
    required this.scaler,
    required this.tokens,
  });

  // The wheel turns twice as fast as the picture; a tick stands for 2.5
  // degrees of the picture.
  static const double _speed = 2;
  static const double _step = 5;
  static const double _tick = _step / _speed;

  final double degrees;
  final String text;
  final TextStyle style;
  final TextScaler scaler;
  final EditorWheelTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;
    // The ticks a half turn of the wheel shows, by the angle each is for.
    final first = ((degrees * _speed - 90) / _step).ceil();
    final last = ((degrees * _speed + 90) / _step).floor();
    for (var i = first; i <= last; i++) {
      final angle = (i * _step - degrees * _speed) * math.pi / 180;
      final value = i * _tick;
      final isZero = i == 0;
      final isActive =
          isZero ||
          (degrees > 0 && value > 0 && value < degrees) ||
          (degrees < 0 && value < 0 && value > degrees);
      final color = isActive ? tokens.active : tokens.tick;
      final box = isZero ? tokens.zeroSize : tokens.tickSize;
      final sine = math.sin(angle);
      canvas.drawRect(
        Rect.fromCenter(
          center: center + Offset(radius * sine, 0),
          width: box.width,
          height: box.height,
        ),
        Paint()..color = color.withValues(alpha: color.a * (1 - sine * sine)),
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: center,
          width: tokens.needleSize.width,
          height: tokens.needleSize.height,
        ),
        const Radius.circular(2),
      ),
      Paint()..color = tokens.active,
    );
    _paintNumber(canvas, size);
  }

  // Between the top and the needle, whatever the user's text size is.
  void _paintNumber(Canvas canvas, Size size) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    final room = (size.height - tokens.needleSize.height) / 2 - 1;
    final scale = math.min(1, room / painter.height).toDouble();
    final baseline = painter.computeDistanceToActualBaseline(
      TextBaseline.alphabetic,
    );
    // A larger text grows down from the top; the plain one stands on its line.
    final top = scale < 1
        ? 0.0
        : math.max(0, math.min(tokens.labelBaseline - baseline, room));
    canvas
      ..save()
      ..translate(size.width / 2, top.toDouble())
      ..scale(scale);
    painter.paint(canvas, Offset(-painter.width / 2, 0));
    canvas.restore();
    painter.dispose();
  }

  @override
  bool shouldRepaint(_WheelPainter oldDelegate) =>
      oldDelegate.degrees != degrees ||
      oldDelegate.style != style ||
      oldDelegate.scaler != scaler ||
      oldDelegate.tokens != tokens;
}

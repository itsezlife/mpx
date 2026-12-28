import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A ripple with lengths of its own: it grows from where it was pressed over
/// the whole button, and fades once the press ends.
@immutable
final class EditorRipple extends InteractiveInkFeatureFactory {
  /// Creates the ripple.
  const EditorRipple({
    this.grows = const Duration(milliseconds: 650),
    this.fades = const Duration(milliseconds: 200),
    this.curve = Curves.easeOutQuint,
  });

  /// How long it takes to cover the button.
  final Duration grows;

  /// How long it takes to go.
  final Duration fades;

  /// How it grows; it fades evenly.
  final Curve curve;

  /// This ripple with the given fields replaced.
  EditorRipple copyWith({Duration? grows, Duration? fades, Curve? curve}) =>
      EditorRipple(
        grows: grows ?? this.grows,
        fades: fades ?? this.fades,
        curve: curve ?? this.curve,
      );

  @override
  InteractiveInkFeature create({
    required MaterialInkController controller,
    required RenderBox referenceBox,
    required Offset position,
    required Color color,
    required TextDirection textDirection,
    bool containedInkWell = false,
    RectCallback? rectCallback,
    BorderRadius? borderRadius,
    ShapeBorder? customBorder,
    double? radius,
    VoidCallback? onRemoved,
  }) => _Ripple(
    this,
    controller: controller,
    referenceBox: referenceBox,
    color: color,
    position: position,
    textDirection: textDirection,
    // Without a well of its own the button is a circle about its middle.
    circle: containedInkWell ? null : radius ?? Material.defaultSplashRadius,
    rectCallback: rectCallback,
    borderRadius: borderRadius ?? BorderRadius.zero,
    customBorder: customBorder,
    onRemoved: onRemoved,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorRipple &&
      other.grows == grows &&
      other.fades == fades &&
      other.curve == curve;

  @override
  int get hashCode => Object.hash(grows, fades, curve);
}

final class _Ripple extends InteractiveInkFeature {
  _Ripple(
    this.motion, {
    required super.controller,
    required super.referenceBox,
    required super.color,
    required this.position,
    required this.textDirection,
    required this.circle,
    required this.rectCallback,
    required this.borderRadius,
    super.customBorder,
    super.onRemoved,
  }) {
    _growth = AnimationController(
      vsync: controller.vsync,
      duration: motion.grows,
    )..addListener(controller.markNeedsPaint);
    _going =
        AnimationController(vsync: controller.vsync, duration: motion.fades)
          ..addListener(controller.markNeedsPaint)
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed) dispose();
          });
    controller.addInkFeature(this);
    unawaited(_growth.forward());
  }

  final EditorRipple motion;
  final Offset position;
  final TextDirection textDirection;
  final double? circle;
  final RectCallback? rectCallback;
  final BorderRadius borderRadius;
  late final AnimationController _growth;
  late final AnimationController _going;

  @override
  void confirm() => unawaited(_going.forward());

  @override
  void cancel() => unawaited(_going.forward());

  @override
  void dispose() {
    _growth.dispose();
    _going.dispose();
    super.dispose();
  }

  Rect get _place => switch (circle) {
    final radius? => Rect.fromCircle(
      center: referenceBox.size.center(Offset.zero),
      radius: radius,
    ),
    null => rectCallback?.call() ?? Offset.zero & referenceBox.size,
  };

  @override
  void paintFeature(Canvas canvas, Matrix4 transform) {
    final place = _place;
    final reach = [
      place.topLeft,
      place.topRight,
      place.bottomLeft,
      place.bottomRight,
    ].map((corner) => (corner - position).distance).reduce(math.max);
    paintInkCircle(
      canvas: canvas,
      transform: transform,
      paint: Paint()
        ..color = color.withValues(alpha: color.a * (1 - _going.value)),
      center: position,
      radius: reach * motion.curve.transform(_growth.value),
      textDirection: textDirection,
      customBorder: circle == null ? customBorder : const CircleBorder(),
      borderRadius: borderRadius,
      clipCallback: () => place,
    );
  }
}

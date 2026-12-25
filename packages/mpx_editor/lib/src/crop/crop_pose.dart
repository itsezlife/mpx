import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// A crop in full precision, where a [GeometryPart] is rounded: a gesture
/// goes through states no recipe may hold (off the picture, between two grid
/// steps). It becomes a part only through [toPart], which restores both.
///
/// Internal to the engine.
@internal
@immutable
final class CropPose {
  /// Creates the pose.
  const CropPose({
    required this.center,
    required this.size,
    this.degrees = 0,
    this.turns = 0,
    this.mirrored = false,
  });

  /// The pose [part] describes.
  CropPose.of(GeometryPart part)
    : center = Offset(part.center.x, part.center.y),
      size = Size(part.size.width, part.size.height),
      degrees = part.angle.degrees,
      turns = part.quarterTurns,
      mirrored = part.mirrored;

  /// The kept rectangle's centre in source space.
  final Offset center;

  /// The kept rectangle's size, before [turns].
  final Size size;

  /// The free turn, clockwise.
  final double degrees;

  /// Right angles clockwise, 0 to 3.
  final int turns;

  /// Whether it is flipped, before [turns].
  final bool mirrored;

  /// Whether width and height change places on screen.
  bool get isSideways => turns.isOdd;

  /// [size] as it stands on screen.
  Size get shown => isSideways ? size.flipped : size;

  /// This pose with the given fields replaced; [shown] sets [size] as it
  /// stands on screen under the new [turns].
  CropPose copyWith({
    Offset? center,
    Size? size,
    Size? shown,
    double? degrees,
    int? turns,
    bool? mirrored,
  }) {
    final newTurns = (turns ?? this.turns) % 4;
    return CropPose(
      center: center ?? this.center,
      size: shown == null
          ? size ?? this.size
          : newTurns.isOdd
          ? shown.flipped
          : shown,
      degrees: degrees ?? this.degrees,
      turns: newTurns,
      mirrored: mirrored ?? this.mirrored,
    );
  }

  /// The level box around the turned kept rectangle: it lies inside the
  /// picture exactly when the rectangle does.
  Size get bounds {
    final radians = degrees * math.pi / 180;
    final cos = math.cos(radians).abs();
    final sin = math.sin(radians).abs();
    return Size(
      size.width * cos + size.height * sin,
      size.width * sin + size.height * cos,
    );
  }

  /// How many times larger the kept rectangle could be and still fit.
  double roomIn(Size source) {
    final box = bounds;
    return math.min(source.width / box.width, source.height / box.height);
  }

  /// How many times this crop goes into the largest one of its ratio.
  double zoomIn(Size source) =>
      math.min(source.width / size.width, source.height / size.height);

  /// The nearest centre at which the kept rectangle is inside; the middle
  /// along a side where it is too large.
  Offset insideCenter(Size source) {
    final box = bounds;
    return Offset(
      _within(center.dx, box.width / 2, source.width),
      _within(center.dy, box.height / 2, source.height),
    );
  }

  /// This pose inside the picture: made smaller when it is too large, then
  /// shifted.
  CropPose coveredBy(Size source) {
    final smaller = copyWith(size: size * math.min<double>(1, roomIn(source)));
    return smaller.copyWith(center: smaller.insideCenter(source));
  }

  /// The largest crop of [ratio] (width by height on screen) about this
  /// centre that fits in [box], a size on screen.
  CropPose largestIn(Size box, double ratio) =>
      copyWith(shown: largestOf(box, ratio));

  /// The largest size of [ratio] in [box].
  static Size largestOf(Size box, double ratio) =>
      box.width > box.height * ratio
      ? Size(box.height * ratio, box.height)
      : Size(box.width, box.width / ratio);

  /// This pose with a free turn of a right angle written as a quarter turn.
  /// Both cut the same pixels; only one is canonical.
  CropPose get normalized {
    if (degrees.abs() != 90) return this;
    final clockwise = (degrees > 0) != mirrored;
    return CropPose(
      center: center,
      size: size.flipped,
      turns: (turns + (clockwise ? 1 : 3)) % 4,
      mirrored: mirrored,
    );
  }

  /// The recipe's value for this pose: rounded, and inside [source].
  GeometryPart toPart(MediaDimensions source, {EditRatio? ratio}) =>
      GeometryPart(
        center: SourcePoint(center.dx, center.dy),
        size: SourceSize(size.width, size.height),
        angle: EditAngle.degrees(degrees),
        quarterTurns: turns,
        mirrored: mirrored,
        ratio: ratio,
      ).fittedTo(source);

  static double _within(double center, double half, double extent) =>
      half * 2 >= extent
      ? extent / 2
      : center.clamp(half, extent - half).toDouble();
}

/// Where a pose stands on screen: the frame, and the picture under it.
///
/// A movement goes from one placement to another, so what differs between
/// two poses (a turn, a flip) is a number here that can be in between.
///
/// Internal to the engine.
@internal
@immutable
final class CropPlacement {
  /// Creates the placement.
  const CropPlacement({
    required this.frame,
    required this.focus,
    required this.scale,
    required this.degrees,
    required this.quarter,
    required this.mirrored,
    this.flip = 1,
  });

  /// [pose] with its kept rectangle on [frame].
  CropPlacement.of(CropPose pose, this.frame)
    : focus = pose.center,
      scale = frame.width / pose.shown.width,
      degrees = pose.degrees,
      quarter = pose.turns * 90,
      mirrored = pose.mirrored,
      flip = 1;

  /// The placement [t] of the way from [a] to [b], which are written with the
  /// same [mirrored].
  CropPlacement.lerp(CropPlacement a, CropPlacement b, double t)
    : frame = Rect.lerp(a.frame, b.frame, t)!,
      focus = Offset.lerp(a.focus, b.focus, t)!,
      scale = _mix(a.scale, b.scale, t),
      degrees = _mix(a.degrees, b.degrees, t),
      quarter = _mix(a.quarter, b.quarter, t),
      mirrored = b.mirrored,
      flip = _mix(a.flip, b.flip, t);

  /// The frame.
  final Rect frame;

  /// The source point under the frame's centre.
  final Offset focus;

  /// Logical pixels for one source pixel.
  final double scale;

  /// The free turn, clockwise.
  final double degrees;

  /// The quarter turns, in degrees.
  final double quarter;

  /// Whether the picture is flipped before [quarter].
  final bool mirrored;

  /// The share of its width the picture shows across the screen: 1 as it is,
  /// -1 flipped, in between on its way.
  final double flip;

  /// The same look written with [mirrored] the other way round.
  ///
  /// A flip before a turn is a flip across the screen after the opposite
  /// turn, so [quarter] and [flip] change sign.
  CropPlacement withMirrored({required bool mirrored}) =>
      mirrored == this.mirrored
      ? this
      : CropPlacement(
          frame: frame,
          focus: focus,
          scale: scale,
          degrees: degrees,
          quarter: -quarter,
          mirrored: mirrored,
          flip: -flip,
        );

  /// The same look with [quarter] moved by full turns to within half a turn
  /// of [other].
  CropPlacement nearQuarter(double other) =>
      withQuarter(quarter - 360 * ((quarter - other) / 360).roundToDouble());

  /// This placement with another [quarter].
  CropPlacement withQuarter(double quarter) => CropPlacement(
    frame: frame,
    focus: focus,
    scale: scale,
    degrees: degrees,
    quarter: quarter,
    mirrored: mirrored,
    flip: flip,
  );

  // The linear part of the way from source space to the screen: the free
  // turn, the flip, the quarter turns, the flip across the screen, the scale.
  ({double xx, double xy, double yx, double yy}) get _linear {
    final free = degrees * math.pi / 180;
    final right = quarter * math.pi / 180;
    final (cf, sf) = (math.cos(free), math.sin(free));
    final (cr, sr) = (math.cos(right), math.sin(right));
    final m = mirrored ? -1.0 : 1.0;
    return (
      xx: flip * scale * (cr * m * cf - sr * sf),
      xy: flip * scale * (-cr * m * sf - sr * cf),
      yx: scale * (sr * m * cf + cr * sf),
      yy: scale * (-sr * m * sf + cr * cf),
    );
  }

  /// Where a source-space step of [delta] goes on screen.
  Offset stepToScreen(Offset delta) {
    final l = _linear;
    return Offset(
      l.xx * delta.dx + l.xy * delta.dy,
      l.yx * delta.dx + l.yy * delta.dy,
    );
  }

  /// The source-space step that goes by [delta] on screen. Not for a
  /// placement on its way through a flip.
  Offset stepToSource(Offset delta) {
    final l = _linear;
    final det = l.xx * l.yy - l.xy * l.yx;
    return Offset(
      (l.yy * delta.dx - l.xy * delta.dy) / det,
      (l.xx * delta.dy - l.yx * delta.dx) / det,
    );
  }

  /// The source point at [position] on screen.
  Offset toSource(Offset position) =>
      focus + stepToSource(position - frame.center);

  /// The transform from source space, column-major.
  Float64List get matrix {
    final l = _linear;
    final origin = frame.center - stepToScreen(focus);
    return Float64List(16)
      ..[0] = l.xx
      ..[1] = l.yx
      ..[4] = l.xy
      ..[5] = l.yy
      ..[10] = 1
      ..[12] = origin.dx
      ..[13] = origin.dy
      ..[15] = 1;
  }

  /// Whether the two look the same to the eye.
  bool isCloseTo(CropPlacement other) {
    final (a, b) = (matrix, other.matrix);
    return _near(frame.left, other.frame.left) &&
        _near(frame.top, other.frame.top) &&
        _near(frame.right, other.frame.right) &&
        _near(frame.bottom, other.frame.bottom) &&
        // A step of the matrix is felt over a frame's width.
        [0, 1, 4, 5].every((i) => (a[i] - b[i]).abs() < 1e-5 * scale.abs()) &&
        _near(a[12], b[12]) &&
        _near(a[13], b[13]);
  }

  static bool _near(double a, double b) => (a - b).abs() < 0.05;

  static double _mix(double from, double to, double t) =>
      from + (to - from) * t;
}

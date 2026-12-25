import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:mpx_core/src/edit/edit_grid.dart';
import 'package:mpx_core/src/edit/source_space.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';

/// What is kept of the picture and how it is turned.
///
/// It reads in this order:
///
/// 1. the picture turns by [angle] about [center];
/// 2. the upright rectangle of [size] at [center] is cut from it (so on the
///    untouched picture that rectangle is turned by `-angle`);
/// 3. the cut is mirrored left to right when [mirrored];
/// 4. it turns clockwise by [quarterTurns] right angles.
///
/// The shape a crop frame is drawn with is not here: it belongs to the
/// frame, and cutting to it belongs to the output spec.
///
/// Whether a geometry changes anything, and whether it shows past the
/// picture, depend on the picture, so both are asked with its size:
/// [isIdentityOn] and [fittedTo]. An edit recipe asks both at construction.
@immutable
final class GeometryPart {
  /// Creates the geometry. [quarterTurns] wraps into 0 to 3.
  const GeometryPart({
    required this.center,
    required this.size,
    this.angle = EditAngle.zero,
    int quarterTurns = 0,
    this.mirrored = false,
    this.ratio,
  }) : quarterTurns = quarterTurns % 4;

  /// The whole of a picture of [source] size, upright: where a crop starts.
  factory GeometryPart.full(MediaDimensions source) => GeometryPart(
    center: SourcePoint(source.width / 2, source.height / 2),
    size: SourceSize(source.width.toDouble(), source.height.toDouble()),
  );

  /// How far a rectangle may miss an edge and still count as on it, in source
  /// pixels: above what rounding the centre, the size and the angle can add
  /// up to, below what could be seen.
  static const double _tolerance = 1 / 16;

  /// The centre of the kept rectangle.
  final SourcePoint center;

  /// The size of the kept rectangle, before [quarterTurns].
  final SourceSize size;

  /// The free turn of the picture under the kept rectangle.
  final EditAngle angle;

  /// Right angles clockwise, 0 to 3.
  final int quarterTurns;

  /// Whether the result is flipped left to right, before [quarterTurns].
  final bool mirrored;

  /// The ratio the user locked, of [size] as it stands before
  /// [quarterTurns]; null when free. A hint for opening the crop again: it
  /// changes no pixel, so alone it is no edit.
  final EditRatio? ratio;

  /// Whether this leaves a picture of [source] size as it is.
  bool isIdentityOn(MediaDimensions source) =>
      quarterTurns == 0 && !mirrored && _keepsAll(source);

  /// This geometry with its rectangle inside a picture of [source] size, so
  /// that no empty corner shows: scaled down in its own ratio when it is too
  /// large, then shifted. The same value when it already is inside.
  GeometryPart fittedTo(MediaDimensions source) {
    if (_keepsAll(source)) {
      final full = GeometryPart.full(source);
      return copyWith(center: full.center, size: full.size);
    }
    final bounds = _bounds;
    if (_isInside(bounds, source)) return this;
    final scale = math.min(
      1,
      math.min(source.width / bounds.width, source.height / bounds.height),
    );
    final (:width, :height) = (
      width: bounds.width * scale,
      height: bounds.height * scale,
    );
    return copyWith(
      center: SourcePoint(
        _within(center.x, width / 2, source.width.toDouble()),
        _within(center.y, height / 2, source.height.toDouble()),
      ),
      size: scale == 1
          ? size
          : SourceSize(
              EditGrid.lengthBelow(size.width * scale),
              EditGrid.lengthBelow(size.height * scale),
            ),
    );
  }

  /// This geometry with the given fields replaced; [withRatio] sets [ratio].
  GeometryPart copyWith({
    SourcePoint? center,
    SourceSize? size,
    EditAngle? angle,
    int? quarterTurns,
    bool? mirrored,
  }) => GeometryPart(
    center: center ?? this.center,
    size: size ?? this.size,
    angle: angle ?? this.angle,
    quarterTurns: quarterTurns ?? this.quarterTurns,
    mirrored: mirrored ?? this.mirrored,
    ratio: ratio,
  );

  /// This geometry with [ratio] locked, or free when null.
  GeometryPart withRatio(EditRatio? ratio) => GeometryPart(
    center: center,
    size: size,
    angle: angle,
    quarterTurns: quarterTurns,
    mirrored: mirrored,
    ratio: ratio,
  );

  bool _keepsAll(MediaDimensions source) =>
      angle == EditAngle.zero &&
      _near(center.x, source.width / 2) &&
      _near(center.y, source.height / 2) &&
      _near(size.width, source.width.toDouble()) &&
      _near(size.height, source.height.toDouble());

  // The box around the turned rectangle. The picture's edges are level, so
  // the rectangle is inside the picture exactly when this box is.
  ({double width, double height}) get _bounds {
    final cos = math.cos(angle.radians).abs();
    final sin = math.sin(angle.radians).abs();
    return (
      width: size.width * cos + size.height * sin,
      height: size.width * sin + size.height * cos,
    );
  }

  bool _isInside(
    ({double width, double height}) bounds,
    MediaDimensions source,
  ) =>
      center.x - bounds.width / 2 >= -_tolerance &&
      center.y - bounds.height / 2 >= -_tolerance &&
      center.x + bounds.width / 2 <= source.width + _tolerance &&
      center.y + bounds.height / 2 <= source.height + _tolerance;

  static bool _near(double a, double b) => (a - b).abs() <= _tolerance;

  // [center] moved so that [half] on either side stays within [extent]; the
  // middle when it cannot.
  static double _within(double center, double half, double extent) =>
      half * 2 >= extent
      ? extent / 2
      : center.clamp(half, extent - half).toDouble();

  @override
  bool operator ==(Object other) =>
      other is GeometryPart &&
      other.center == center &&
      other.size == size &&
      other.angle == angle &&
      other.quarterTurns == quarterTurns &&
      other.mirrored == mirrored &&
      other.ratio == ratio;

  @override
  int get hashCode =>
      Object.hash(center, size, angle, quarterTurns, mirrored, ratio);

  @override
  String toString() =>
      'GeometryPart($size at $center, ${angle.degrees}°, '
      'turns: $quarterTurns, mirrored: $mirrored, ratio: $ratio)';
}

/// A width to height ratio in lowest terms, so 1600:900 is 16:9.
@immutable
final class EditRatio {
  /// Creates the ratio; throws an [ArgumentError] unless both are positive.
  factory EditRatio(int width, int height) {
    if (width <= 0) throw ArgumentError.value(width, 'width', 'Not positive');
    if (height <= 0) {
      throw ArgumentError.value(height, 'height', 'Not positive');
    }
    final divisor = width.gcd(height);
    return EditRatio._(width ~/ divisor, height ~/ divisor);
  }

  const EditRatio._(this.width, this.height);

  /// The width's share.
  final int width;

  /// The height's share.
  final int height;

  /// Width divided by height.
  double get value => width / height;

  /// The same ratio standing instead of lying, or the reverse.
  EditRatio get inverted => EditRatio._(height, width);

  @override
  bool operator ==(Object other) =>
      other is EditRatio && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(width, height);

  @override
  String toString() => '$width:$height';
}

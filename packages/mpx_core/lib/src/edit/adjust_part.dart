import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/edit/edit_color.dart';
import 'package:mpx_core/src/edit/edit_grid.dart';
import 'package:mpx_core/src/edit/source_space.dart';

/// A colour or detail tool with one value.
///
/// Values are normalised: 0 changes nothing, 1 is the tool's full strength
/// and, for a [signed] tool, -1 its full strength the other way. The scale a
/// slider shows is the editor's policy, so one recipe looks the same whatever
/// slider set it.
///
/// The [name] is the tool's identity in a stored recipe: never renamed.
enum AdjustTool {
  /// Local contrast, evened out tile by tile.
  enhance(signed: false),

  /// Brightness.
  exposure(signed: true),

  /// Contrast around the middle grey.
  contrast(signed: true),

  /// Strength of colour.
  saturation(signed: true),

  /// Blue to yellow.
  warmth(signed: true),

  /// Lifted blacks, as on an old print.
  fade(signed: false),

  /// Brightness of the light areas.
  highlights(signed: true),

  /// Brightness of the dark areas.
  shadows(signed: true),

  /// Darkened corners.
  vignette(signed: false),

  /// Film grain.
  grain(signed: false),

  /// Sharper edges.
  sharpen(signed: false),

  /// Softened skin.
  skin(signed: false);

  const AdjustTool({required this.signed});

  /// Whether the tool works both ways from 0.
  final bool signed;

  /// The lowest value: -1 or 0.
  double get min => signed ? -1 : 0;

  /// The highest value.
  double get max => 1;
}

/// Which tones a tint colours. The [name] is its identity in a stored recipe.
enum AdjustTintRange {
  /// The dark areas.
  shadows,

  /// The light areas.
  highlights,
}

/// The colour changes of a picture: slider tools, tints, a regional blur and
/// tone curves.
///
/// Only what changes something is held. A value closer than [threshold] to
/// its default, a tint or a blur without intensity, and a linear curve are
/// dropped at construction, so a slider brought back to the middle leaves the
/// part equal to one never touched.
///
/// The passes run in a fixed order, whatever order the tools were used in:
/// skin, enhance, sharpen; curves, shadows and highlights, contrast, fade,
/// saturation, tints, exposure, warmth, grain, vignette; regional blur.
@immutable
final class AdjustPart {
  /// Creates the part; [values] clamp to each tool's range.
  AdjustPart({
    Map<AdjustTool, double> values = const {},
    Map<AdjustTintRange, AdjustTint> tints = const {},
    RegionalBlur? blur,
    ToneCurves? curves,
  }) : this._(
         values: Map.unmodifiable({
           // By the enum's order, not the caller's: the encoded form of equal
           // parts must be equal too.
           for (final tool in AdjustTool.values)
             tool: ?_value(tool, values[tool]),
         }),
         tints: Map.unmodifiable({
           for (final range in AdjustTintRange.values)
             range: ?switch (tints[range]) {
               final tint? when tint.intensity >= threshold => tint,
               _ => null,
             },
         }),
         blur: switch (blur) {
           final blur? when blur.intensity >= threshold => blur,
           _ => null,
         },
         curves: curves ?? ToneCurves.linear,
       );

  const AdjustPart._({
    required this.values,
    required this.tints,
    required this.blur,
    required this.curves,
  });

  /// The distance from a default below which a value counts as the default.
  static const double threshold = 0.005;

  /// The slider tools that change something, in [AdjustTool]'s order.
  final Map<AdjustTool, double> values;

  /// The tints that change something.
  final Map<AdjustTintRange, AdjustTint> tints;

  /// The regional blur, or null when off.
  final RegionalBlur? blur;

  /// The tone curves; [ToneCurves.linear] when untouched.
  final ToneCurves curves;

  /// Whether nothing is changed.
  bool get isIdentity =>
      values.isEmpty && tints.isEmpty && blur == null && curves.isIdentity;

  /// The value of [tool]; 0, its default, when it is not set.
  double valueOf(AdjustTool tool) => values[tool] ?? 0;

  /// This part with [tool] at [value].
  AdjustPart withValue(AdjustTool tool, double value) => AdjustPart(
    values: {...values, tool: value},
    tints: tints,
    blur: blur,
    curves: curves,
  );

  /// This part with [range] tinted by [tint], or not when null.
  AdjustPart withTint(AdjustTintRange range, AdjustTint? tint) => AdjustPart(
    values: values,
    tints: {
      for (final MapEntry(:key, :value) in tints.entries)
        if (key != range) key: value,
      range: ?tint,
    },
    blur: blur,
    curves: curves,
  );

  /// This part with [blur], or without one when null.
  AdjustPart withBlur(RegionalBlur? blur) =>
      AdjustPart(values: values, tints: tints, blur: blur, curves: curves);

  /// This part with [curves].
  AdjustPart withCurves(ToneCurves curves) =>
      AdjustPart(values: values, tints: tints, blur: blur, curves: curves);

  static double? _value(AdjustTool tool, double? value) {
    if (value == null) return null;
    final rounded = EditGrid.fraction(
      value,
      tool.name,
      min: tool.min,
      max: tool.max,
    );
    return rounded.abs() < threshold ? null : rounded;
  }

  @override
  bool operator ==(Object other) =>
      identical(other, this) ||
      other is AdjustPart &&
          mapEquals(other.values, values) &&
          mapEquals(other.tints, tints) &&
          other.blur == blur &&
          other.curves == curves;

  // Both maps hold their keys in one order, so hashing in sequence is safe.
  @override
  int get hashCode => Object.hash(
    Object.hashAll(values.keys),
    Object.hashAll(values.values),
    Object.hashAll(tints.keys),
    Object.hashAll(tints.values),
    blur,
    curves,
  );

  @override
  String toString() =>
      'AdjustPart(${values.length} tools, ${tints.length} tints, '
      'blur: ${blur?.shape.name}, curves: ${!curves.isIdentity})';
}

/// A colour laid into the dark or the light areas.
@immutable
final class AdjustTint {
  /// Creates the tint; [color] is taken without its alpha, [intensity] clamps
  /// to 0 to 1.
  AdjustTint(EditColor color, {required double intensity})
    : color = color.opaque,
      intensity = EditGrid.fraction(intensity, 'intensity');

  /// The colour, opaque: how strong it is, is [intensity].
  final EditColor color;

  /// The strength, 0 to 1.
  final double intensity;

  @override
  bool operator ==(Object other) =>
      other is AdjustTint &&
      other.color == color &&
      other.intensity == intensity;

  @override
  int get hashCode => Object.hash(color, intensity);

  @override
  String toString() => 'AdjustTint($intensity)';
}

/// The shape a regional blur leaves sharp. The [name] is its identity in a
/// stored recipe.
enum RegionalBlurShape {
  /// Sharp inside a circle.
  radial,

  /// Sharp along a band.
  linear,
}

/// A blur of the picture outside a sharp region, with a soft edge between.
///
/// Its measures are fractions, not source pixels, because their limits are:
/// the centre is held inside the picture and the edge keeps a least width at
/// any size, without the part knowing the picture.
@immutable
final class RegionalBlur {
  /// Creates the blur within its limits: the centre inside the picture,
  /// [falloff] at least [minFalloff], [size] at least [minEdge] above it.
  factory RegionalBlur({
    required RegionalBlurShape shape,
    required double size,
    required double falloff,
    required EditAngle angle,
    required double intensity,
    double centerX = 0.5,
    double centerY = 0.5,
  }) {
    final inner = EditGrid.fraction(
      falloff,
      'falloff',
      min: minFalloff,
      max: double.maxFinite,
    );
    return RegionalBlur._(
      shape: shape,
      centerX: EditGrid.fraction(centerX, 'centerX'),
      centerY: EditGrid.fraction(centerY, 'centerY'),
      size: EditGrid.fraction(
        size,
        'size',
        min: inner + minEdge,
        max: double.maxFinite,
      ),
      falloff: inner,
      angle: angle,
      intensity: EditGrid.fraction(intensity, 'intensity'),
    );
  }

  const RegionalBlur._({
    required this.shape,
    required this.centerX,
    required this.centerY,
    required this.size,
    required this.falloff,
    required this.angle,
    required this.intensity,
  });

  /// The least [falloff].
  static const double minFalloff = 0.1;

  /// The least width of the soft edge: how far [size] stays above [falloff].
  static const double minEdge = 0.02;

  /// What stays sharp.
  final RegionalBlurShape shape;

  /// The centre's place across the picture, 0 at the left to 1 at the right.
  final double centerX;

  /// The centre's place down the picture, 0 at the top to 1 at the bottom.
  final double centerY;

  /// Where the blur reaches its full strength: the distance from the centre
  /// (from the band's middle line when linear), as a fraction of the
  /// picture's shorter side.
  final double size;

  /// Where the blur begins, measured as [size] is; closer in, the picture is
  /// sharp.
  final double falloff;

  /// The direction of a linear blur's band. A radial one keeps it, so
  /// switching back to linear finds the band where it was.
  final EditAngle angle;

  /// The strength, 0 to 1.
  final double intensity;

  /// This blur with the given fields replaced, within the same limits.
  RegionalBlur copyWith({
    RegionalBlurShape? shape,
    double? centerX,
    double? centerY,
    double? size,
    double? falloff,
    EditAngle? angle,
    double? intensity,
  }) => RegionalBlur(
    shape: shape ?? this.shape,
    centerX: centerX ?? this.centerX,
    centerY: centerY ?? this.centerY,
    size: size ?? this.size,
    falloff: falloff ?? this.falloff,
    angle: angle ?? this.angle,
    intensity: intensity ?? this.intensity,
  );

  @override
  bool operator ==(Object other) =>
      other is RegionalBlur &&
      other.shape == shape &&
      other.centerX == centerX &&
      other.centerY == centerY &&
      other.size == size &&
      other.falloff == falloff &&
      other.angle == angle &&
      other.intensity == intensity;

  @override
  int get hashCode =>
      Object.hash(shape, centerX, centerY, size, falloff, angle, intensity);

  @override
  String toString() =>
      'RegionalBlur.${shape.name}($centerX, $centerY, size: $size, '
      'falloff: $falloff, intensity: $intensity)';
}

/// The channel a tone curve works on. The [name] is its identity in a stored
/// recipe.
enum CurveChannel {
  /// Red, green and blue together.
  all,

  /// Red alone.
  red,

  /// Green alone.
  green,

  /// Blue alone.
  blue,
}

/// One of the five points of a tone curve, dark to light.
enum ToneLevel {
  /// The darkest tones.
  blacks,

  /// The dark tones.
  shadows,

  /// The middle tones.
  midtones,

  /// The light tones.
  highlights,

  /// The lightest tones.
  whites,
}

/// Five output levels, 0 to 1, one per [ToneLevel]; the curve through them is
/// drawn by whoever renders it.
@immutable
final class ToneCurve {
  /// Creates the curve from five [levels], blacks to whites. A level within
  /// [AdjustPart.threshold] of its default becomes the default.
  ToneCurve(List<double> levels)
    : levels = levels.length == ToneLevel.values.length
          ? List.unmodifiable([
              for (final (index, level) in levels.indexed)
                _level(level, _linear[index]),
            ])
          : throw ArgumentError.value(levels.length, 'levels', 'Not five');

  const ToneCurve._(this.levels);

  static const List<double> _linear = [0, 0.25, 0.5, 0.75, 1];

  /// The curve that changes nothing.
  static const ToneCurve linear = ToneCurve._(_linear);

  /// The levels, blacks to whites.
  final List<double> levels;

  /// Whether nothing is changed.
  bool get isIdentity => this == linear;

  /// The output of [level].
  double of(ToneLevel level) => levels[level.index];

  /// This curve with [level] at [value].
  ToneCurve withLevel(ToneLevel level, double value) => ToneCurve([
    for (final (index, current) in levels.indexed)
      index == level.index ? value : current,
  ]);

  static double _level(double value, double initial) {
    final rounded = EditGrid.fraction(value, 'levels');
    return (rounded - initial).abs() < AdjustPart.threshold ? initial : rounded;
  }

  @override
  bool operator ==(Object other) =>
      other is ToneCurve && listEquals(other.levels, levels);

  @override
  int get hashCode => Object.hashAll(levels);

  @override
  String toString() => 'ToneCurve($levels)';
}

/// A tone curve per channel.
@immutable
final class ToneCurves {
  /// Creates the curves; a channel left out is linear.
  const ToneCurves({
    this.all = ToneCurve.linear,
    this.red = ToneCurve.linear,
    this.green = ToneCurve.linear,
    this.blue = ToneCurve.linear,
  });

  /// The curves that change nothing.
  static const ToneCurves linear = ToneCurves();

  /// The curve of the three channels together.
  final ToneCurve all;

  /// The curve of red.
  final ToneCurve red;

  /// The curve of green.
  final ToneCurve green;

  /// The curve of blue.
  final ToneCurve blue;

  /// Whether nothing is changed.
  bool get isIdentity => this == linear;

  /// The curve of [channel].
  ToneCurve of(CurveChannel channel) => switch (channel) {
    CurveChannel.all => all,
    CurveChannel.red => red,
    CurveChannel.green => green,
    CurveChannel.blue => blue,
  };

  /// These curves with [curve] on [channel].
  ToneCurves withChannel(CurveChannel channel, ToneCurve curve) => ToneCurves(
    all: channel == CurveChannel.all ? curve : all,
    red: channel == CurveChannel.red ? curve : red,
    green: channel == CurveChannel.green ? curve : green,
    blue: channel == CurveChannel.blue ? curve : blue,
  );

  @override
  bool operator ==(Object other) =>
      other is ToneCurves &&
      other.all == all &&
      other.red == red &&
      other.green == green &&
      other.blue == blue;

  @override
  int get hashCode => Object.hash(all, red, green, blue);

  @override
  String toString() => 'ToneCurves($all, $red, $green, $blue)';
}

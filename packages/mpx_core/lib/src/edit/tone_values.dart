import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/edit/adjust_part.dart';
import 'package:mpx_core/src/edit/edit_color.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';

/// The per-pixel tools of an [AdjustPart] as the numbers a shader takes.
///
/// A picture is drawn by a Flutter shader and a video by native ones. All of
/// them take these numbers, made here once, and compute the same formulas;
/// `ToneReference` in `testing.dart` is those formulas in Dart, which each
/// shader is tested against.
///
/// Not here: the tone curves (a table, `ToneCurveTable`) and the tools that
/// need a pass of their own (enhance, sharpen, skin, regional blur).
@immutable
final class ToneValues {
  /// The numbers of [part].
  factory ToneValues.of(AdjustPart part) {
    double value(AdjustTool tool) => part.valueOf(tool);
    final saturation = value(AdjustTool.saturation);
    return ToneValues._(
      shadows: 1 + value(AdjustTool.shadows) * 0.55,
      highlights: 1 + value(AdjustTool.highlights) * 0.75,
      contrast: 1 + value(AdjustTool.contrast) * 0.3,
      fade: value(AdjustTool.fade),
      saturation: 1 + (saturation > 0 ? saturation * 1.05 : saturation),
      shadowsTint: ToneTint._of(part.tints[AdjustTintRange.shadows]),
      highlightsTint: ToneTint._of(part.tints[AdjustTintRange.highlights]),
      exposure: value(AdjustTool.exposure),
      warmth: value(AdjustTool.warmth),
      grain: value(AdjustTool.grain) * 0.04,
      vignette: value(AdjustTool.vignette),
    );
  }

  const ToneValues._({
    required this.shadows,
    required this.highlights,
    required this.contrast,
    required this.fade,
    required this.saturation,
    required this.shadowsTint,
    required this.highlightsTint,
    required this.exposure,
    required this.warmth,
    required this.grain,
    required this.vignette,
  });

  /// 0.45 to 1.55; 1 changes nothing.
  final double shadows;

  /// 0.25 to 1.75; 1 changes nothing.
  final double highlights;

  /// The slope around the middle grey, 0.7 to 1.3; 1 changes nothing.
  final double contrast;

  /// 0 to 1; 0 changes nothing.
  final double fade;

  /// 0, grey, to 2.05; 1 changes nothing.
  final double saturation;

  /// The colour laid into the dark areas.
  final ToneTint shadowsTint;

  /// The colour laid into the light areas.
  final ToneTint highlightsTint;

  /// -1 to 1; 0 changes nothing.
  final double exposure;

  /// -1 to 1; 0 changes nothing.
  final double warmth;

  /// How far the noise moves a colour, 0 to 0.04; 0 changes nothing.
  final double grain;

  /// 0 to 1; 0 changes nothing.
  final double vignette;

  /// The numbers in one row, in the order the tools are applied: [shadows],
  /// [highlights], [contrast], [fade], [saturation], [shadowsTint],
  /// [highlightsTint] (each red, green, blue, amount), [exposure], [warmth],
  /// [grain], [vignette].
  List<double> toFloats() => [
    shadows,
    highlights,
    contrast,
    fade,
    saturation,
    ...shadowsTint._floats,
    ...highlightsTint._floats,
    exposure,
    warmth,
    grain,
    vignette,
  ];

  /// How many cells of grain lie across and down a picture whose upright
  /// original is [source].
  ///
  /// A cell is 2.3 pixels of the original at no more than 2560 on its longer
  /// side, whatever size is drawn: a preview has the grain of the result.
  static ({double x, double y}) grainCells(MediaDimensions source) {
    final longest = math.max(source.width, source.height);
    final scale = math.min(1, _grainSide / longest) / _grainCell;
    return (x: source.width * scale, y: source.height * scale);
  }

  static const int _grainSide = 2560;
  static const double _grainCell = 2.3;

  @override
  bool operator ==(Object other) =>
      other is ToneValues &&
      other.shadows == shadows &&
      other.highlights == highlights &&
      other.contrast == contrast &&
      other.fade == fade &&
      other.saturation == saturation &&
      other.shadowsTint == shadowsTint &&
      other.highlightsTint == highlightsTint &&
      other.exposure == exposure &&
      other.warmth == warmth &&
      other.grain == grain &&
      other.vignette == vignette;

  @override
  int get hashCode => Object.hash(
    shadows,
    highlights,
    contrast,
    fade,
    saturation,
    shadowsTint,
    highlightsTint,
    exposure,
    warmth,
    grain,
    vignette,
  );

  @override
  String toString() => 'ToneValues(${toFloats()})';
}

/// A tint as a shader takes it.
@immutable
final class ToneTint {
  const ToneTint._(this.red, this.green, this.blue, this.amount);

  factory ToneTint._of(AdjustTint? tint) => tint == null
      ? none
      : ToneTint._(
          _channel(tint.color, 16),
          _channel(tint.color, 8),
          _channel(tint.color, 0),
          tint.intensity * 2,
        );

  /// No tint.
  static const ToneTint none = ToneTint._(0, 0, 0, 0);

  /// Red, 0 to 1.
  final double red;

  /// Green, 0 to 1.
  final double green;

  /// Blue, 0 to 1.
  final double blue;

  /// The strength, 0 to 2: half the intensity already takes the whole tint,
  /// more goes past it.
  final double amount;

  List<double> get _floats => [red, green, blue, amount];

  static double _channel(EditColor color, int shift) =>
      (color.argb >> shift & 0xFF) / 255;

  @override
  bool operator ==(Object other) =>
      other is ToneTint &&
      other.red == red &&
      other.green == green &&
      other.blue == blue &&
      other.amount == amount;

  @override
  int get hashCode => Object.hash(red, green, blue, amount);

  @override
  String toString() => 'ToneTint(${_floats.join(', ')})';
}

import 'package:mpx_core/src/edit/adjust_part.dart';
import 'package:mpx_core/src/edit/edit_color.dart';
import 'package:mpx_core/src/edit/testing/tone_reference.dart';
import 'package:mpx_core/src/edit/tone_values.dart';
import 'package:mpx_core/src/pixels/pixel_image.dart';
import 'package:mpx_core/src/video/video_tone.dart';

/// What every native chain that draws a [VideoTone] is held to: the same
/// cases, the same measure and the same bound, for an export and a player, on
/// each platform.
abstract final class VideoToneParity {
  /// How far, of 255, a frame's bytes may be from the formula in the mean. A
  /// plain encode of a clean clip takes about 1 of it. A tool past it is not
  /// offered for videos.
  static const double tolerance = 2;

  /// One row for each tool at two values, then the tints and the curves, then
  /// all of them at once.
  static final Map<String, AdjustPart> cases = {
    for (final tool in VideoTone.support.tools)
      for (final value in tool.signed ? const [-0.6, 0.8] : const [0.4, 1.0])
        '${tool.name} $value': AdjustPart(values: {tool: value}),
    'tint of the shadows': AdjustPart(
      tints: {AdjustTintRange.shadows: _tint(0xFFFF8800, 0.5)},
    ),
    'tint of the highlights': AdjustPart(
      tints: {AdjustTintRange.highlights: _tint(0xFF1E88E5, 0.5)},
    ),
    'both tints, strong': AdjustPart(
      tints: {
        AdjustTintRange.shadows: _tint(0xFF7E57C2, 1),
        AdjustTintRange.highlights: _tint(0xFFFFD600, 0.8),
      },
    ),
    'curve of all': AdjustPart(
      curves: ToneCurves(all: ToneCurve(const [0.1, 0.18, 0.5, 0.85, 0.95])),
    ),
    'curves of the channels': AdjustPart(
      curves: ToneCurves(
        red: ToneCurve(const [0, 0.35, 0.6, 0.8, 1]),
        green: ToneCurve(const [0.05, 0.2, 0.5, 0.75, 0.9]),
        blue: ToneCurve(const [0.2, 0.3, 0.45, 0.65, 0.8]),
      ),
    ),
    'all together': AdjustPart(
      values: const {
        AdjustTool.exposure: 0.2,
        AdjustTool.contrast: 0.3,
        AdjustTool.saturation: -0.3,
        AdjustTool.warmth: 0.4,
        AdjustTool.fade: 0.2,
        AdjustTool.highlights: -0.4,
        AdjustTool.shadows: 0.5,
        AdjustTool.vignette: 0.6,
      },
      tints: {AdjustTintRange.shadows: _tint(0xFF1E88E5, 0.3)},
      curves: ToneCurves(
        all: ToneCurve(const [0, 0.3, 0.55, 0.75, 1]),
        blue: ToneCurve(const [0.1, 0.3, 0.5, 0.75, 1]),
      ),
    ),
  };

  /// What a chain with [adjust] makes of [frame], the whole frame upright.
  static PixelImage expected(PixelImage frame, AdjustPart? adjust) {
    final drawn = adjust == null ? null : VideoTone.support.of(adjust);
    if (drawn == null || drawn.isIdentity) return frame;
    return ToneReference(
      ToneValues.of(drawn),
      source: frame.size,
      curves: drawn.curves,
    ).apply(frame);
  }

  /// The mean difference of a colour byte, of 255; both of one size.
  static double difference(PixelImage a, PixelImage b) {
    if (a.size != b.size) throw ArgumentError('${a.size} against ${b.size}');
    var sum = 0;
    for (var i = 0; i < a.rgba.length; i++) {
      if (i % 4 != 3) sum += (a.rgba[i] - b.rgba[i]).abs();
    }
    return sum / (a.rgba.length ~/ 4 * 3);
  }

  /// What of the change from [frame] to [expected] is missing in [actual], as
  /// a share: 0 when all of it is there, 1 when none is. A gentle tool can be
  /// within [tolerance] without being drawn at all; this tells.
  static double missing(
    PixelImage actual, {
    required PixelImage frame,
    required PixelImage expected,
  }) => difference(actual, expected) / difference(frame, expected);

  static AdjustTint _tint(int argb, double intensity) =>
      AdjustTint(EditColor(argb), intensity: intensity);
}

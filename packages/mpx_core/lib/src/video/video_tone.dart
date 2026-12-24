import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/edit/adjust_part.dart';
import 'package:mpx_core/src/edit/adjust_support.dart';
import 'package:mpx_core/src/edit/tone_curve_table.dart';
import 'package:mpx_core/src/edit/tone_values.dart';

/// The colour changes of a video in the one form its native chains read, the
/// export's and the player's.
///
/// ## Format
///
/// [values]: 17 doubles, `ToneValues.toFloats`.
///
/// | index | what | changes nothing at |
/// | --- | --- | --- |
/// | 0 | shadows | 1 |
/// | 1 | highlights | 1 |
/// | 2 | contrast | 1 |
/// | 3 | fade | 0 |
/// | 4 | saturation | 1 |
/// | 5 to 8 | shadows tint: red, green, blue, amount | amount 0 |
/// | 9 to 12 | highlights tint: red, green, blue, amount | amount 0 |
/// | 13 | exposure | 0 |
/// | 14 | warmth | 0 |
/// | 15 | grain: always 0 here, a tool for stills | 0 |
/// | 16 | vignette | 0 |
///
/// [curves]: null when no curve is changed, else the bytes of a
/// `ToneCurveTable`: 256 by 2 pixels, RGBA, rows packed, opaque. Its sampler
/// is linear, clamped to the edge, without mipmaps; where a value is read is
/// with the table.
///
/// ## What a chain does with it
///
/// The formulas and their order are `ToneReference`'s (`testing.dart`): the
/// curves first, when there are any, the rest by index. They work on the
/// frame upright, whole and in SDR BT.709, on the colours as they are stored,
/// before anything is laid over it, cut or scaled. The place a vignette is
/// measured from is a fraction of that whole frame.
@immutable
final class VideoTone {
  const VideoTone._({required this.values, required this.curves});

  /// The form of [adjust], or null when a video shows it untouched. What
  /// [support] lacks is left out.
  static VideoTone? of(AdjustPart? adjust) {
    if (adjust == null) return null;
    final drawn = support.of(adjust);
    if (drawn.isIdentity) return null;
    return VideoTone._(
      values: Float64List.fromList(ToneValues.of(drawn).toFloats()),
      curves: drawn.curves.isIdentity
          ? null
          : ToneCurveTable.of(drawn.curves).pixels.rgba,
    );
  }

  /// What the form can hold.
  static const AdjustSupport support = AdjustSupport.perPixel;

  /// The numbers of the tools.
  final Float64List values;

  /// The table of the curves, or null without one.
  final Uint8List? curves;

  @override
  bool operator ==(Object other) =>
      other is VideoTone &&
      listEquals(other.values, values) &&
      listEquals(other.curves, curves);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(values),
    curves == null ? null : Object.hashAll(curves!),
  );

  @override
  String toString() => 'VideoTone($values, curves: ${curves != null})';
}

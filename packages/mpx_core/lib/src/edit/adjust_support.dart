import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/edit/adjust_part.dart';

/// Which colour changes a renderer can draw.
///
/// The editor's own renderer draws all of them. A video's effect chain draws
/// fewer, so it says which; an editor offers no other tool for a video.
@immutable
final class AdjustSupport {
  /// Creates the set.
  const AdjustSupport({
    this.tools = const {},
    this.tints = false,
    this.curves = false,
    this.blur = false,
  });

  /// Draws nothing.
  static const AdjustSupport none = AdjustSupport();

  /// What needs no other pixel of the picture, and so costs little on every
  /// frame of a video. Local contrast, detail and blur do; grain and skin are
  /// for stills.
  ///
  /// Local contrast has another reason too: learned anew from every frame, it
  /// changes a still background whenever something moves beside it.
  static const AdjustSupport perPixel = AdjustSupport(
    tools: {
      AdjustTool.exposure,
      AdjustTool.contrast,
      AdjustTool.saturation,
      AdjustTool.warmth,
      AdjustTool.fade,
      AdjustTool.highlights,
      AdjustTool.shadows,
      AdjustTool.vignette,
    },
    tints: true,
    curves: true,
  );

  /// The slider tools drawn.
  final Set<AdjustTool> tools;

  /// Whether tints are drawn.
  final bool tints;

  /// Whether tone curves are drawn.
  final bool curves;

  /// Whether the regional blur is drawn.
  final bool blur;

  /// What of [part] is drawn; equal to [part] when all of it is.
  AdjustPart of(AdjustPart part) => AdjustPart(
    values: {
      for (final MapEntry(key: tool, :value) in part.values.entries)
        if (tools.contains(tool)) tool: value,
    },
    tints: tints ? part.tints : const {},
    blur: blur ? part.blur : null,
    curves: curves ? part.curves : null,
  );

  @override
  bool operator ==(Object other) =>
      other is AdjustSupport &&
      setEquals(other.tools, tools) &&
      other.tints == tints &&
      other.curves == curves &&
      other.blur == blur;

  @override
  int get hashCode =>
      Object.hash(Object.hashAllUnordered(tools), tints, curves, blur);

  @override
  String toString() =>
      'AdjustSupport(${tools.length} tools, tints: $tints, curves: $curves, '
      'blur: $blur)';
}

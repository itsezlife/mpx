import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';

/// Colours each pixel by itself: curves, shadows and highlights, contrast,
/// fade, saturation, tints, exposure, warmth, grain, vignette, in that order
/// in one pass.
///
/// Its part is the adjust part without the tools that have a step of their
/// own, so moving one of those leaves this one's value as it was.
final class ToneStep extends RenderStep<AdjustPart>
    with UnbuiltStep<AdjustPart> {
  static const Set<AdjustTool> _elsewhere = {
    AdjustTool.skin,
    AdjustTool.enhance,
    AdjustTool.sharpen,
  };

  @override
  AdjustPart? partOf(EditRecipe recipe) {
    final adjust = recipe.adjust;
    if (adjust == null) return null;
    final part = AdjustPart(
      values: {
        for (final MapEntry(key: tool, :value) in adjust.values.entries)
          if (!_elsewhere.contains(tool)) tool: value,
      },
      tints: adjust.tints,
      curves: adjust.curves,
    );
    return part.isIdentity ? null : part;
  }
}

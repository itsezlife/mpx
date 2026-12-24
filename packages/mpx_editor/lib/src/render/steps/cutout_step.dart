import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';

/// Multiplies the alpha of everything below by the mask, then lays the outline
/// under what is left.
final class CutoutStep extends RenderStep<CutoutPart>
    with UnbuiltStep<CutoutPart> {
  @override
  CutoutPart? partOf(EditRecipe recipe) => recipe.cutout;
}

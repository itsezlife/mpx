import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';

/// Blurs the coloured picture outside a sharp region.
final class RegionalBlurStep extends RenderStep<RegionalBlur>
    with UnbuiltStep<RegionalBlur> {
  @override
  RegionalBlur? partOf(EditRecipe recipe) => recipe.adjust?.blur;
}

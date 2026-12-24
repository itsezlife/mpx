import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';

/// Sharpens edges. Its part is the tool's strength.
final class SharpenStep extends RenderStep<double> with UnbuiltStep<double> {
  @override
  double? partOf(EditRecipe recipe) =>
      recipe.adjust?.values[AdjustTool.sharpen];
}

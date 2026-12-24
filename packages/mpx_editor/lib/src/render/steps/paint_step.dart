import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';

/// Lays the strokes and shapes over the coloured picture. An eraser takes from
/// this layer only, never from what is below.
final class PaintStep extends RenderStep<PaintPart>
    with UnbuiltStep<PaintPart> {
  @override
  PaintPart? partOf(EditRecipe recipe) => recipe.paint;
}

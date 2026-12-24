import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';

/// Lays texts, host content and photos over the paint.
final class EntitiesStep extends RenderStep<EntitiesPart>
    with UnbuiltStep<EntitiesPart> {
  @override
  EntitiesPart? partOf(EditRecipe recipe) => recipe.entities;
}

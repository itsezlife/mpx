import 'package:meta/meta.dart';
import 'package:mpx_core/src/edit/edit_recipe.dart';
import 'package:mpx_core/src/edit/entities_part.dart';
import 'package:mpx_core/src/edit/export_settings.dart';
import 'package:mpx_core/src/edit/recipe_keys.dart';

/// What the user did to an item in an editor, for the preparation to apply:
/// the recipe, the files that go with it and the export settings.
///
/// It is for an item whose edits are applied while it is prepared, a video.
/// An edited still is already a file of its own by then and goes as a plain
/// input.
///
/// ## What is drawn over the picture
///
/// The implementation does not draw strokes, shapes, texts or placed
/// pictures: it gets them drawn, as [overlay], one image with alpha that
/// covers the whole upright source at any resolution. It goes over the
/// picture after `EditRecipe.adjust` and before `EditRecipe.geometry`.
/// Content that moves (`EditEntity$Host.animated`) is not in the overlay.
///
/// `EditRecipe.paint` is therefore not read once the overlay exists. A caller
/// that journals the input may leave the paint out of [recipe], which keeps a
/// long drawing out of the journal.
@immutable
final class PreparationEdits {
  /// Creates the edits. Throws an [ArgumentError] when [recipe] has something
  /// to draw and there is no [overlay] with it: it would be lost silently.
  PreparationEdits({
    required this.recipe,
    required this.directory,
    this.settings = const ExportSettings(),
    this.overlay,
  }) {
    if (overlay == null && needsOverlay(recipe)) {
      throw ArgumentError.notNull('overlay');
    }
  }

  /// What was changed.
  final EditRecipe recipe;

  /// How well the result is kept.
  final ExportSettings settings;

  /// The image of everything drawn over the picture, or null when nothing
  /// is.
  final RecipeAssetId? overlay;

  /// The directory that holds [overlay] and the files [recipe] names.
  final String directory;

  /// Where the file of [asset] is.
  String pathOf(RecipeAssetId asset) => '$directory/${asset.value}';

  /// The paths of every file the edits use: what must stay until the item is
  /// prepared.
  Set<String> get files => {
    if (overlay case final overlay?) pathOf(overlay),
    for (final asset in recipe.assets) pathOf(asset),
  };

  /// Whether [recipe] has something for an [overlay] to show: a drawing, a
  /// text, a placed picture that does not move.
  static bool needsOverlay(EditRecipe recipe) =>
      recipe.paint != null ||
      (recipe.entities?.entities.any(
            (entity) => switch (entity) {
              EditEntity$Host(:final animated) => !animated,
              EditEntity$Text() || EditEntity$Photo() => true,
            },
          ) ??
          false);

  @override
  bool operator ==(Object other) =>
      other is PreparationEdits &&
      other.recipe == recipe &&
      other.settings == settings &&
      other.overlay == overlay &&
      other.directory == directory;

  @override
  int get hashCode => Object.hash(recipe, settings, overlay, directory);

  @override
  String toString() =>
      'PreparationEdits($recipe, $settings, overlay: ${overlay != null})';
}

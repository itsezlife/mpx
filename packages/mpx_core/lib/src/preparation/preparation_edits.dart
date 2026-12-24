import 'package:meta/meta.dart';
import 'package:mpx_core/src/edit/edit_motion.dart';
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
///
/// Content that moves (`EditEntity$Host.animated`) is in the [motion], and so
/// is what is drawn above it; the overlay then holds what lies below. Where
/// nothing is made to move, on a platform without a way to, the overlay shows
/// that content too, as a still.
///
/// With an `EditMotion.picture` the item is a photo that becomes a video: the
/// implementation takes that picture for its frames and does not read the
/// input's own file. The picture has `EditRecipe.adjust` and what lies below
/// in it already, so there is no [overlay], and what is left is the [motion]
/// and `EditRecipe.geometry`.
///
/// `EditRecipe.paint` is therefore not read once the overlay exists. A caller
/// that journals the input may leave the paint out of [recipe], which keeps a
/// long drawing out of the journal.
///
/// ## What stands for it
///
/// A prepared item has a thumbnail. With a [still] it is made from that: the
/// cover the user chose, with the edit in it, and not whatever frame the
/// result happens to begin with.
@immutable
final class PreparationEdits {
  /// Creates the edits. Throws an [ArgumentError] when [recipe] has something
  /// to draw that neither [overlay] nor [motion] can hold ([missing]): it would
  /// be lost silently. So it does for an [overlay] beside a picture that has
  /// it already.
  PreparationEdits({
    required this.recipe,
    required this.directory,
    this.settings = const ExportSettings(),
    this.overlay,
    this.motion,
    this.still,
  }) {
    if (missing(recipe, overlay: overlay, motion: motion) case final name?) {
      throw ArgumentError.notNull(name);
    }
    if (overlay != null && motion?.picture != null) {
      throw ArgumentError.value(overlay, 'overlay', 'The picture has it');
    }
  }

  /// What was changed.
  final EditRecipe recipe;

  /// How well the result is kept.
  final ExportSettings settings;

  /// The image of everything drawn over the picture and below the [motion], or
  /// null when nothing is.
  final RecipeAssetId? overlay;

  /// What moves over the picture, or null when nothing does.
  final EditMotion? motion;

  /// The picture that stands for the video, the edits drawn into it
  /// (`EditResult.stillFile` of an editor); null for the result's first frame.
  /// Should its file be gone the first frame stands in: a send is not refused
  /// for a thumbnail.
  final RecipeAssetId? still;

  /// The directory that holds [overlay], [still], the files of [motion] and
  /// the files [recipe] names.
  final String directory;

  /// Where the file of [asset] is.
  String pathOf(RecipeAssetId asset) => '$directory/${asset.value}';

  /// The paths of every file the edits use: what must stay until the item is
  /// prepared.
  Set<String> get files => {
    if (overlay case final overlay?) pathOf(overlay),
    if (motion case final motion?)
      for (final asset in motion.assets) pathOf(asset),
    if (still case final still?) pathOf(still),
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

  /// What [recipe] draws and nothing holds: `overlay` or `motion`, by the
  /// name of the field; null when all of it is held.
  ///
  /// It cannot tell which entity is in which file, only that there is a file
  /// that can hold it.
  static String? missing(
    EditRecipe recipe, {
    RecipeAssetId? overlay,
    EditMotion? motion,
  }) {
    if (overlay != null) return null;
    if (needsOverlay(recipe) &&
        motion?.above == null &&
        motion?.picture == null) {
      return 'overlay';
    }
    return recipe.entities != null && motion == null ? 'motion' : null;
  }

  @override
  bool operator ==(Object other) =>
      other is PreparationEdits &&
      other.recipe == recipe &&
      other.settings == settings &&
      other.overlay == overlay &&
      other.still == still &&
      other.motion == motion &&
      other.directory == directory;

  @override
  int get hashCode =>
      Object.hash(recipe, settings, overlay, still, motion, directory);

  @override
  String toString() =>
      'PreparationEdits($recipe, $settings, overlay: ${overlay != null}, '
      '$motion)';
}

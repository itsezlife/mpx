import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/edit/edit_recipe.dart';
import 'package:mpx_core/src/edit/edit_recipe_codec.dart';
import 'package:mpx_core/src/edit/recipe_keys.dart';

/// What came of reading a stored recipe: the whole of it, or nothing and why.
///
/// Anything but [RestoredRecipe$Ready] means the edits are gone and the
/// untouched original is what is left; a host opens the item as not edited and
/// may say so. A recipe is never applied in part: a picture missing one of its
/// edits would look finished and be wrong.
@immutable
sealed class RestoredRecipe {
  const RestoredRecipe();

  /// The recipe, whole.
  const factory RestoredRecipe.ready(EditRecipe recipe) = RestoredRecipe$Ready;

  /// Reads [bytes] as `EditRecipeBytesCodec` wrote them. [hasAsset] answers
  /// whether the file of an asset is still there; it is asked once for each
  /// file the recipe names.
  factory RestoredRecipe.read(
    List<int> bytes, {
    required bool Function(RecipeAssetId asset) hasAsset,
  }) {
    final EditRecipe recipe;
    try {
      recipe = const EditRecipeBytesCodec().decode(bytes);
    } on RecipeVersionException catch (error) {
      return RestoredRecipe$NewerVersion(error);
    } on FormatException catch (error) {
      return RestoredRecipe$Corrupt(error);
    }
    final missing = {
      for (final asset in recipe.assets)
        if (!hasAsset(asset)) asset,
    };
    return missing.isEmpty
        ? RestoredRecipe$Ready(recipe)
        : RestoredRecipe$MissingAssets(missing);
  }

  /// The recipe, or null when it could not be restored.
  EditRecipe? get recipeOrNull => switch (this) {
    RestoredRecipe$Ready(:final recipe) => recipe,
    RestoredRecipe$Corrupt() ||
    RestoredRecipe$NewerVersion() ||
    RestoredRecipe$MissingAssets() => null,
  };
}

/// The recipe was read and its files are there.
final class RestoredRecipe$Ready extends RestoredRecipe {
  /// Creates the result.
  const RestoredRecipe$Ready(this.recipe);

  /// The recipe.
  final EditRecipe recipe;

  @override
  bool operator ==(Object other) =>
      other is RestoredRecipe$Ready && other.recipe == recipe;

  @override
  int get hashCode => Object.hash(RestoredRecipe$Ready, recipe);

  @override
  String toString() => 'RestoredRecipe.ready($recipe)';
}

/// The stored form does not read.
final class RestoredRecipe$Corrupt extends RestoredRecipe {
  /// Creates the result.
  const RestoredRecipe$Corrupt(this.error);

  /// What is wrong, naming the field.
  final FormatException error;

  @override
  String toString() => 'RestoredRecipe.corrupt(${error.message})';
}

/// The stored form was written by a newer version of the app.
final class RestoredRecipe$NewerVersion extends RestoredRecipe {
  /// Creates the result.
  const RestoredRecipe$NewerVersion(this.error);

  /// Which version was found, and where.
  final RecipeVersionException error;

  @override
  String toString() => 'RestoredRecipe.newerVersion(${error.version})';
}

/// The recipe reads, but files it names are gone.
final class RestoredRecipe$MissingAssets extends RestoredRecipe {
  /// Creates the result.
  const RestoredRecipe$MissingAssets(this.assets);

  /// The files that are gone.
  final Set<RecipeAssetId> assets;

  @override
  bool operator ==(Object other) =>
      other is RestoredRecipe$MissingAssets && setEquals(other.assets, assets);

  @override
  int get hashCode => Object.hashAllUnordered(assets);

  @override
  String toString() => 'RestoredRecipe.missingAssets(${assets.length})';
}

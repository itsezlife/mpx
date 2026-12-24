import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/render.dart';

/// What a finished session hands to the host, which stores it.
///
/// The host keeps [encoded], [settings] and the names of [files], and gives
/// the first two back to edit the item again. When a new result takes the
/// place of an old one, the files to delete are
/// `old.files.difference(result.files)`: a file both name is still in use.
@immutable
final class EditResult {
  /// Creates the result.
  const EditResult({
    required this.recipe,
    required this.encoded,
    required this.settings,
    this.stillFile,
    this.still,
    this.overlay,
    this.motion,
    this.motionLoss,
  });

  /// The edit. Empty when the user took back all there was: the item is as it
  /// was, and a host that keeps edits drops them.
  final EditRecipe recipe;

  /// The [recipe] as `EditRecipeBytesCodec` writes it: opaque bytes to store.
  final Uint8List encoded;

  /// What the user chose about the file.
  final ExportSettings settings;

  /// The name of the rendered photo. Of a video, which is made when it is
  /// sent, it is the picture that stands for it: its cover, or its first
  /// frame, with the edit. Null where that could not be read, and for a video
  /// that is as it was. It goes with the video as `PreparationEdits.still`.
  final RecipeAssetId? stillFile;

  /// What is in the [stillFile].
  final RenderedStill? still;

  /// The name of the image of all that is drawn over a video, for
  /// `PreparationEdits.overlay`; null when nothing is, and for a photo. What
  /// lies above something that moves is in the [motion] instead.
  final RecipeAssetId? overlay;

  /// What moves over the item, for `PreparationEdits.motion`; null when
  /// nothing does. Its files are made for this result: the [recipe] knows
  /// nothing of them, and edited again it plays as it did.
  final EditMotion? motion;

  /// What of the content that moves is not in the result as it was in the
  /// editor; null when all of it is.
  final MotionLoss? motionLoss;

  /// Whether the item is a photo that is sent as a short video without sound,
  /// because something moves over it. The [stillFile] is its first frame, for
  /// what stands for it, or for a host that sends the photo all the same.
  bool get becomesVideo => motion?.picture != null;

  /// Every file it owns: what the [recipe] names, the [stillFile], the
  /// [overlay] and the files of the [motion].
  Set<RecipeAssetId> get files => {
    ...recipe.assets,
    ?stillFile,
    ?overlay,
    ...?motion?.assets,
  };

  @override
  String toString() =>
      'EditResult($recipe, $settings, $still, $motion, '
      '${files.length} files)';
}

/// What a result cannot keep of content that moves.
enum MotionLoss {
  /// It stands still at its first frame: the item cannot move here, or not as
  /// it is to come out.
  still,

  /// It moves, but something that stands still and lay between two that move is
  /// now under both or over both.
  order,
}

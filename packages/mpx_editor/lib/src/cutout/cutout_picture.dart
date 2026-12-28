import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/cutout/cutout_policy.dart';

/// What the cutout needs of whoever has the picture: its pixels for the
/// segmenter, a file for the mask, and a word when the cut is on screen.
///
/// The session meets it. A host that uses `CutoutController` alone writes its
/// own, or cuts by hand only.
abstract interface class CutoutPicture {
  /// The untouched picture, upright, as large as it is worked on.
  Future<PixelImage> readStill();

  /// Makes the mask file of [subjects], found in a still of [size], together:
  /// softened at the edge as [edge] says, greyscale, white where the picture
  /// stays. Returns the name the recipe calls it by.
  Future<RecipeAssetId> addMask(
    MediaDimensions size,
    List<SegmentedInstance> subjects,
    CutoutEdge edge,
  );

  /// Completes when the picture on screen is the cut one.
  Future<void> shown();
}

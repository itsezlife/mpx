import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/edit/edit_recipe.dart' show EditRecipe;
import 'package:mpx_core/src/edit/frame_loop.dart' show FrameLoop;
import 'package:mpx_core/src/edit/recipe_keys.dart';
import 'package:mpx_core/src/edit/source_space.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/preparation/source_video.dart';

/// What moves over the picture of an edited item, ready for an export: the
/// loops, where each lies, and what is drawn above them.
///
/// It is made from a recipe when an edit is finished, beside the image of what
/// stands still, and like that image it can be made again: the recipe does not
/// name its files, and editing the item once more starts from the recipe.
///
/// ## The order
///
/// What stands still is split once. From the bottom up: the picture, the image
/// of what lies below (`PreparationEdits.overlay`), the moving [overlays] in
/// their order, the image of what lies [above] them.
///
/// ## A still that moves
///
/// A photo with something moving over it is sent as a short video without
/// sound. Its frames are [picture], which holds the photo and all that lies
/// below the overlays; there is no image for below then.
@immutable
final class EditMotion {
  /// Describes what moves; throws an [ArgumentError] when nothing does.
  EditMotion({required List<MovingOverlay> overlays, this.above, this.picture})
    : overlays = List.unmodifiable(overlays) {
    if (overlays.isEmpty) {
      throw ArgumentError.value(overlays, 'overlays', 'Nothing moves');
    }
  }

  /// What moves, the lowest first. Several may show one file.
  final List<MovingOverlay> overlays;

  /// The image of what is drawn above all [overlays]; like the one below them
  /// it has alpha and covers the whole upright source. Null when nothing is.
  final RecipeAssetId? above;

  /// The frames under all of it when the item is a photo; null when it is a
  /// video, which has its own.
  final MotionPicture? picture;

  /// Every file it names.
  Set<RecipeAssetId> get assets => {
    for (final overlay in overlays) overlay.loop,
    ?above,
    ?picture?.file,
  };

  @override
  bool operator ==(Object other) =>
      other is EditMotion &&
      listEquals(other.overlays, overlays) &&
      other.above == above &&
      other.picture == picture;

  @override
  int get hashCode => Object.hash(Object.hashAll(overlays), above, picture);

  @override
  String toString() =>
      'EditMotion(${overlays.length}, above: ${above != null}, '
      'picture: $picture)';
}

/// One loop laid over the picture, from the first moment of the output to the
/// last, the same in every one of its rounds.
@immutable
final class MovingOverlay {
  /// Places [loop].
  const MovingOverlay({
    required this.loop,
    required this.period,
    required this.frameRate,
    required this.center,
    required this.size,
    this.angle = EditAngle.zero,
    this.mirrored = false,
  });

  /// The file of its frames, a [FrameLoop].
  final RecipeAssetId loop;

  /// When the loop begins again: [FrameLoop.period].
  final Duration period;

  /// The loop's frames a second: [FrameLoop.frameRate].
  final int frameRate;

  /// The middle of its box, in source space.
  final SourcePoint center;

  /// The size of its box before the turn. A frame fills it, whatever its
  /// pixels.
  final SourceSize size;

  /// The turn of the box about [center].
  final EditAngle angle;

  /// Whether the frames are flipped left to right, before the turn.
  final bool mirrored;

  @override
  bool operator ==(Object other) =>
      other is MovingOverlay &&
      other.loop == loop &&
      other.period == period &&
      other.frameRate == frameRate &&
      other.center == center &&
      other.size == size &&
      other.angle == angle &&
      other.mirrored == mirrored;

  @override
  int get hashCode =>
      Object.hash(loop, period, frameRate, center, size, angle, mirrored);

  @override
  String toString() =>
      'MovingOverlay($period at $frameRate, $center, $size, '
      '${angle.degrees}°, mirrored: $mirrored)';
}

/// The photo of an [EditMotion], for an export to show for as long as it lasts.
@immutable
final class MotionPicture {
  /// Describes the picture.
  const MotionPicture({
    required this.file,
    required this.size,
    required this.duration,
    this.frameRate = 30,
  });

  /// The image: the whole upright source before [EditRecipe.geometry], at any
  /// resolution, its colours changed and all that lies below the moving
  /// overlays drawn in. It is opaque.
  final RecipeAssetId file;

  /// Its size in pixels.
  final MediaDimensions size;

  /// How long the output plays.
  final Duration duration;

  /// The output's frames a second.
  final int frameRate;

  /// The picture as the video it stands for, which a plan is made from.
  SourceVideo get video => SourceVideo(
    dimensions: size,
    duration: duration,
    codec: SourceCodec.other,
    frameRate: frameRate.toDouble(),
    hasAudio: false,
  );

  @override
  bool operator ==(Object other) =>
      other is MotionPicture &&
      other.file == file &&
      other.size == size &&
      other.duration == duration &&
      other.frameRate == frameRate;

  @override
  int get hashCode => Object.hash(file, size, duration, frameRate);

  @override
  String toString() => 'MotionPicture($size, $duration at $frameRate)';
}

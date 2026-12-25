import 'dart:async';
import 'dart:typed_data';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/cutout/cutout.dart';

/// A [CutoutPicture] of one alpha, worked on at [still], that keeps what masks
/// were made of.
final class FakeCutoutPicture implements CutoutPicture {
  /// The size of what [readStill] gives.
  static const MediaDimensions still = MediaDimensions(200, 150);

  /// The alpha of every pixel of the still.
  int alpha = 0xFF;

  /// How often the still was read.
  int reads = 0;

  /// The subjects of each mask made.
  final List<List<SegmentedInstance>> masks = [];

  /// Holds the next masks back until it completes.
  Completer<void>? gate;

  /// Fails the next masks with this, while it is set.
  Error? failure;

  @override
  Future<PixelImage> readStill() async {
    reads++;
    return PixelImage(
      size: still,
      rgba: Uint8List(still.width * still.height * 4)
        ..fillRange(0, still.width * still.height * 4, alpha),
    );
  }

  /// Throws an [ArgumentError] for a mask that is not of [still].
  @override
  Future<RecipeAssetId> addMask(
    MediaDimensions size,
    List<SegmentedInstance> subjects,
    CutoutEdge edge,
  ) async {
    await gate?.future;
    if (failure case final failure?) throw failure;
    if (size != still) throw ArgumentError.value(size, 'size');
    masks.add(subjects);
    return RecipeAssetId('mask-${masks.length}.png');
  }

  @override
  Future<void> shown() async {}
}

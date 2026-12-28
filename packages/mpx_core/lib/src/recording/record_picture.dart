import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';

/// A moving picture a skin paints by itself: the camera while a round video
/// records, the recorded video in its preview.
///
/// Paint a `Texture` of [textureId] at [size], turned by [quarterTurns]
/// clockwise, then flipped left to right when [isMirrored]. A round shows the
/// centre square of that, as the file does.
@immutable
final class RecordPicture {
  /// Creates a picture.
  const RecordPicture({
    required this.textureId,
    required this.size,
    this.quarterTurns = 0,
    this.isMirrored = false,
    this.isStill = false,
    this.uprightInLandscape,
  });

  /// The texture that holds the frames.
  final int textureId;

  /// The size of the frames as the texture holds them, before any turn.
  final MediaDimensions size;

  /// Quarter turns clockwise that stand the frames upright.
  final int quarterTurns;

  /// Whether the picture is shown mirrored, as a front camera's is. The file
  /// is not.
  final bool isMirrored;

  /// Whether the frames stand still for now: the camera is changing, or
  /// comes back from a pause. The texture keeps the last frame, and a skin
  /// may cover it.
  final bool isStill;

  /// The shape of the interface [quarterTurns] is for: true when it is wider
  /// than tall, null when the platform does not say or it does not matter. A
  /// skin laid out in the other shape has a turn that is out of date and
  /// waits for the next one.
  final bool? uprightInLandscape;

  /// The size of the picture once it stands upright.
  MediaDimensions get uprightSize =>
      quarterTurns.isOdd ? MediaDimensions(size.height, size.width) : size;

  @override
  bool operator ==(Object other) =>
      other is RecordPicture &&
      other.textureId == textureId &&
      other.size == size &&
      other.quarterTurns == quarterTurns &&
      other.isMirrored == isMirrored &&
      other.isStill == isStill &&
      other.uprightInLandscape == uprightInLandscape;

  @override
  int get hashCode => Object.hash(
    textureId,
    size,
    quarterTurns,
    isMirrored,
    isStill,
    uprightInLandscape,
  );

  @override
  String toString() =>
      'RecordPicture($textureId, $size, turns: $quarterTurns, '
      'mirrored: $isMirrored, still: $isStill)';
}

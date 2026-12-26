import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// Shows the recorded picture of a round video in the preview of a record
/// session. The host's: this package has no player.
///
/// ## Contract
///
/// - [open] gives a picture at once; its handle is null until the first frame.
/// - The handle may change, and is null again when the texture is gone.
/// - After [RoundPreviewPicture.close], which is idempotent, nothing is told
///   any more and the player behind it is free.
/// - A file that cannot be shown stays without a handle. Nothing is thrown.
///
/// `RoundPreviewPicturesContract` (in `testing.dart`) holds every
/// implementation to this.
abstract interface class RoundPreviewPictures {
  /// Opens the picture of [take], a round video.
  RoundPreviewPicture open(RecordedTake take);
}

/// The picture of one take, open until [close].
abstract interface class RoundPreviewPicture {
  /// What a skin paints, once there is a frame.
  ValueListenable<RecordPicture?> get picture;

  /// Gives the player up.
  void close();
}

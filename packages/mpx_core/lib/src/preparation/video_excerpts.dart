import 'package:mpx_core/src/edit/video_part.dart';
import 'package:mpx_core/src/preparation/media_preparation.dart';
import 'package:mpx_core/src/preparation/preparation_edits.dart';

/// The seam through which an editor sees a video as sending it would make it:
/// a short range of it, exported.
///
/// Implemented by the capture package over its transcoder; the host hands it
/// to the editor's page. It is for looking at only, so an export of something
/// that is sent always comes first: an excerpt neither keeps it waiting nor
/// takes the encoder from it.
///
/// `VideoExcerptsContract` (in `testing.dart`) holds every implementation to
/// this.
abstract interface class VideoExcerpts {
  /// Starts to make [range] of the untouched video at [path], as sending it
  /// with [edits] would: at the same size and bitrates, with everything drawn
  /// into it. [range] is in the source's time and takes the place of the
  /// recipe's trim; the excerpt starts at zero with the frame shown at its
  /// start.
  VideoExcerpt make(
    String path, {
    required PreparationEdits edits,
    required VideoTrim range,
  });
}

/// One excerpt, from `VideoExcerpts.make` until [release].
abstract interface class VideoExcerpt {
  /// The path of the finished file, there until [release].
  ///
  /// Fails with a [PreparationException]: [PreparationCancelled] once it was
  /// released, and when it gave way to an export, [PreparationFailed]
  /// otherwise. A failed one has left no file.
  Future<String> get file;

  /// Stops it, or deletes its file. Completes once that is done. Idempotent.
  Future<void> release();
}

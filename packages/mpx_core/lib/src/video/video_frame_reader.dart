import 'dart:ui' as ui;

import 'package:mpx_core/src/pipeline/cancellation_token.dart';

/// How near the asked time a frame must be.
enum VideoFramePrecision {
  /// The very frame that shows at that time.
  exact,

  /// A frame near it, whichever is quickest to reach: enough for a strip of
  /// small pictures.
  nearby,
}

/// One frame of a video.
final class VideoFrame {
  /// Creates the frame.
  const VideoFrame({required this.time, required this.image});

  /// When it shows in the video; not after the asked time for an exact one,
  /// but where the first frame shows later than that.
  final Duration time;

  /// The picture, upright and as the file holds it, without the effects a
  /// player may be drawing, in SDR. Whoever asked for the frame owns it.
  final ui.Image image;

  /// Lets [image] go.
  void dispose() => image.dispose();

  @override
  String toString() => 'VideoFrame($time, ${image.width} x ${image.height})';
}

/// Reads single frames of one video, beside its playback and without moving
/// it: the strip under a trim, a chosen cover, the paused picture an editor
/// draws itself.
///
/// Implemented by the player package. Whoever made the reader releases it; a
/// user of this interface never does.
///
/// `VideoFrameReaderContract` (in `testing.dart`) holds every implementation
/// to this.
abstract interface class VideoFrameReader {
  /// The frame at [position], which is clamped to the video's picture: where
  /// that begins later than its sound, the first frame stands for the start.
  ///
  /// The longer side is at most [maxSide] pixels, the shape kept and never
  /// scaled up; without it the frame comes at its full size.
  ///
  /// Requests may be made at once; they are answered in the order made.
  /// Completes with null when [cancellation] fires, or the reader is
  /// released, before the frame is there. Fails with a [VideoFrameFailed].
  Future<VideoFrame?> frameAt(
    Duration position, {
    int? maxSide,
    VideoFramePrecision precision = VideoFramePrecision.exact,
    CancellationToken? cancellation,
  });
}

/// A frame could not be read.
final class VideoFrameFailed implements Exception {
  /// Creates the failure.
  const VideoFrameFailed(this.code, {this.cause});

  /// The [code] of a video the platform cannot read.
  static const String unreadable = 'unreadable';

  /// A short, stable reason free of user content: [unreadable], or the
  /// implementation's own.
  final String code;

  /// The underlying error, for logs; may carry user content.
  final Object? cause;

  @override
  String toString() => 'VideoFrameFailed($code)';
}

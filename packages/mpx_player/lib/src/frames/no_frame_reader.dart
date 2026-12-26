import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/frames/player_frame_reader.dart';

/// The [PlayerFrameReader] of a backend that reads no single frames: every
/// request fails, until it is let go.
final class NoFrameReader implements PlayerFrameReader {
  bool _isReleased = false;

  @override
  Future<VideoFrame?> frameAt(
    Duration position, {
    int? maxSide,
    VideoFramePrecision precision = VideoFramePrecision.exact,
    CancellationToken? cancellation,
  }) async => _isReleased
      ? null
      : throw const VideoFrameFailed(VideoFrameFailed.unreadable);

  @override
  void release() => _isReleased = true;
}

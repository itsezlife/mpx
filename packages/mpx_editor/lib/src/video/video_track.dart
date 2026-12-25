import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// The place of a strip on screen and the time it shows, left to right on
/// every locale: how times become positions and back.
@immutable
final class VideoTrack {
  /// Creates the track of a video of [videoSize].
  const VideoTrack({
    required this.rect,
    required this.window,
    required this.videoSize,
    required this.pixelRatio,
  });

  /// Where the strip lies, without what the handles add beside it.
  final Rect rect;

  /// The time from its left edge to its right one.
  final VideoTrim window;

  /// The size of a full frame.
  final MediaDimensions videoSize;

  /// Physical pixels in a logical one.
  final double pixelRatio;

  // The shape of a cell: the video's, but no wider than 4:3 and no narrower
  // than 9:16, so that a panorama still gives several frames.
  double get _cellAspect =>
      (videoSize.width / videoSize.height).clamp(9 / 16, 4 / 3);

  /// How many frames fill the strip.
  int get frameCount =>
      math.max(1, (rect.width / (rect.height * _cellAspect)).ceil());

  /// The longest side of a frame that covers a cell, in physical pixels. It
  /// does not follow the strip's width, so a resized window reads no frame
  /// again.
  int get frameSide {
    final height = rect.height * pixelRatio;
    final scale = math.max(
      height / videoSize.height,
      height * _cellAspect / videoSize.width,
    );
    return (math.max(videoSize.width, videoSize.height) * scale).ceil();
  }

  /// Where [time] lies; outside [rect] when the window does not hold it.
  double xOf(Duration time) =>
      rect.left +
      rect.width *
          (time - window.start).inMicroseconds /
          window.duration.inMicroseconds;

  /// The time at [x].
  Duration timeAt(double x) =>
      window.start + window.duration * ((x - rect.left) / rect.width);

  /// This track showing [window].
  VideoTrack showing(VideoTrim window) => VideoTrack(
    rect: rect,
    window: window,
    videoSize: videoSize,
    pixelRatio: pixelRatio,
  );

  @override
  bool operator ==(Object other) =>
      other is VideoTrack &&
      other.rect == rect &&
      other.window == window &&
      other.videoSize == videoSize &&
      other.pixelRatio == pixelRatio;

  @override
  int get hashCode => Object.hash(rect, window, videoSize, pixelRatio);
}

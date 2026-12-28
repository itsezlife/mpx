import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// Why a video is not opened to be edited: it plays, but this device cannot
/// make another video of it ([SourceVideo.isEncodable]). It goes as it is.
@immutable
final class VideoNotEncodable implements Exception {
  /// Creates the reason, of a video in [codec].
  const VideoNotEncodable(this.codec);

  /// What the video is in.
  final SourceCodec codec;

  @override
  bool operator ==(Object other) =>
      other is VideoNotEncodable && other.codec == codec;

  @override
  int get hashCode => Object.hash(VideoNotEncodable, codec);

  @override
  String toString() => 'VideoNotEncodable(${codec.name})';
}

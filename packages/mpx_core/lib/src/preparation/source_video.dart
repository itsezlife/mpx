import 'package:meta/meta.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/preparation/video_output.dart' show VideoOutput;

/// The video codec of a source, as far as compression cares.
enum SourceCodec {
  /// H.264 / AVC: the codec the presets write, so a source can pass through.
  h264,

  /// H.265 / HEVC.
  hevc,

  /// Any other codec.
  other,
}

/// What a transcoder reads from a video before compressing it, and what the
/// size of the result is worked out from ([VideoOutput]).
@immutable
final class SourceVideo {
  /// Describes a source video.
  const SourceVideo({
    required this.dimensions,
    required this.duration,
    required this.codec,
    this.videoBitrate,
    this.frameRate,
    this.hasAudio = true,
  });

  /// The frame size as displayed, after the track's rotation.
  final MediaDimensions dimensions;

  /// The playing time.
  final Duration duration;

  /// The video codec.
  final SourceCodec codec;

  /// The video track's bitrate in bits per second, when the container tells.
  final int? videoBitrate;

  /// Frames a second, when the container tells.
  final double? frameRate;

  /// Whether the source has an audio track.
  final bool hasAudio;

  /// This source with a frame of [dimensions].
  SourceVideo withDimensions(MediaDimensions dimensions) => SourceVideo(
    dimensions: dimensions,
    duration: duration,
    codec: codec,
    videoBitrate: videoBitrate,
    frameRate: frameRate,
    hasAudio: hasAudio,
  );

  @override
  bool operator ==(Object other) =>
      other is SourceVideo &&
      other.dimensions == dimensions &&
      other.duration == duration &&
      other.codec == codec &&
      other.videoBitrate == videoBitrate &&
      other.frameRate == frameRate &&
      other.hasAudio == hasAudio;

  @override
  int get hashCode => Object.hash(
    dimensions,
    duration,
    codec,
    videoBitrate,
    frameRate,
    hasAudio,
  );

  @override
  String toString() =>
      'SourceVideo($dimensions, $duration, $codec, '
      '${videoBitrate ?? '?'} bps, ${frameRate ?? '?'} fps, '
      'audio: $hasAudio)';
}

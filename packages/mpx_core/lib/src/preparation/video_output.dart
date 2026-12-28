import 'package:meta/meta.dart';
import 'package:mpx_core/src/edit/edit_recipe.dart';
import 'package:mpx_core/src/edit/geometry_part.dart';
import 'package:mpx_core/src/edit/source_space.dart';
import 'package:mpx_core/src/edit/video_part.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/preparation/compression_plan.dart';
import 'package:mpx_core/src/preparation/compression_preset.dart';
import 'package:mpx_core/src/preparation/source_video.dart';

/// What sending a video makes of it, worked out before anything runs: the
/// frame, the length, whether samples are copied, and about how large the file
/// will be.
///
/// The one arithmetic behind a transcode and an editor's estimate: the
/// capture package builds its native plan from it and the editor shows it, so
/// what is promised is what is made.
@immutable
final class VideoOutput {
  const VideoOutput._({
    required this.compression,
    required this.duration,
    required this.trim,
    required this.muted,
    required this.geometry,
    required this.isRedrawn,
    required this.estimatedBytes,
  });

  /// What sending [source] at [step] with [recipe] applied makes; with no
  /// [step], at the source's own size and bitrate.
  ///
  /// Samples are copied ([CompressionPlan.passthrough]) when nothing changes a
  /// pixel and the source already fits the step. A mute or a trim of the end
  /// alone does not end that.
  ///
  /// A trim of the start does. A copy cannot begin between two sync frames,
  /// so it would carry the frames back to the one before, hidden from a
  /// viewer but there to be read: what the user cut out must not be sent.
  ///
  /// [overlaid] says that an image is laid over the frames, whatever [recipe]
  /// still holds of its paint and entities. [sourceBytes] is the size of the
  /// source's file, for [estimatedBytes].
  factory VideoOutput.of(
    SourceVideo source, {
    CompressionPreset? step,
    EditRecipe? recipe,
    bool overlaid = false,
    int? sourceBytes,
  }) {
    // The recipe's own idea of the length may be a rounding away from the
    // probe's, and it may have had none.
    final video = source.duration > Duration.zero
        ? recipe?.video?.clampedTo(source.duration)
        : recipe?.video;
    final trim = video?.trim;
    final muted = (video?.muted ?? false) && source.hasAudio;
    final geometry = _geometryOn(recipe, source.dimensions);
    final redrawn =
        overlaid ||
        geometry != null ||
        recipe?.adjust != null ||
        recipe?.paint != null ||
        recipe?.entities != null ||
        recipe?.cutout != null;
    final compression = CompressionPlan.of(
      source.withDimensions(_cut(geometry, source.dimensions)),
      step: step,
      redrawn: redrawn || trim != null && trim.start > Duration.zero,
    );
    final duration = trim?.duration ?? source.duration;
    return VideoOutput._(
      compression: compression,
      duration: duration,
      trim: trim,
      muted: muted,
      geometry: geometry,
      isRedrawn: redrawn,
      estimatedBytes: _estimate(
        source,
        compression,
        duration: duration,
        muted: muted,
        sourceBytes: sourceBytes,
      ),
    );
  }

  /// The frame's size, the bitrates, and whether the source's samples are
  /// copied. The size is as displayed, after the geometry.
  final CompressionPlan compression;

  /// How long the output plays.
  final Duration duration;

  /// The range of the source that plays, or null for all of it.
  final VideoTrim? trim;

  /// Whether the source's sound is left out; false when it has none.
  final bool muted;

  /// What is kept of the frame and how it is turned, in pixels of the source
  /// ([SourceVideo.dimensions]); null for all of it, upright.
  final GeometryPart? geometry;

  /// Whether the edits change pixels, so that every frame is drawn anew.
  final bool isRedrawn;

  /// About how many bytes the file will have, or null when nothing tells.
  ///
  /// Encoded samples weigh their bitrates over [duration]; an encoder may miss
  /// the bitrate it was asked for. Copied ones keep the source's, so they are
  /// its file's share of the time that plays, less the sound when [muted].
  /// Without the file's size the picture's own bitrate and the sound's planned
  /// one stand in.
  final int? estimatedBytes;

  static int? _estimate(
    SourceVideo source,
    CompressionPlan compression, {
    required Duration duration,
    required bool muted,
    required int? sourceBytes,
  }) {
    final sound = source.hasAudio && !muted ? compression.audioBitrate : 0;
    final own = source.videoBitrate;
    if (compression.passthrough) {
      if (sourceBytes != null &&
          source.duration > Duration.zero &&
          (!muted || own == null)) {
        return sourceBytes *
            duration.inMicroseconds ~/
            source.duration.inMicroseconds;
      }
      return own == null ? null : _bytesOf(own + sound, duration);
    }
    return _bytesOf(compression.videoBitrate + sound, duration);
  }

  static int _bytesOf(int bitrate, Duration duration) =>
      bitrate * duration.inMicroseconds ~/ (8 * Duration.microsecondsPerSecond);

  // The recipe's geometry in the pixels of a source of [size]: the editor may
  // have measured the frame another way (a proxy, a player).
  static GeometryPart? _geometryOn(EditRecipe? recipe, MediaDimensions size) {
    final geometry = recipe?.geometry;
    if (recipe == null || geometry == null) return null;
    final made = recipe.source.size;
    if (made == size) return geometry;
    final x = size.width / made.width;
    final y = size.height / made.height;
    final scaled = geometry
        .copyWith(
          center: SourcePoint(geometry.center.x * x, geometry.center.y * y),
          size: SourceSize(geometry.size.width * x, geometry.size.height * y),
        )
        .fittedTo(size);
    return scaled.isIdentityOn(size) ? null : scaled;
  }

  // The size of what [geometry] leaves of a frame of [size], unscaled.
  static MediaDimensions _cut(GeometryPart? geometry, MediaDimensions size) {
    if (geometry == null) return size;
    final width = geometry.size.width.round();
    final height = geometry.size.height.round();
    return geometry.quarterTurns.isOdd
        ? MediaDimensions(height, width)
        : MediaDimensions(width, height);
  }

  @override
  bool operator ==(Object other) =>
      other is VideoOutput &&
      other.compression == compression &&
      other.duration == duration &&
      other.trim == trim &&
      other.muted == muted &&
      other.geometry == geometry &&
      other.isRedrawn == isRedrawn &&
      other.estimatedBytes == estimatedBytes;

  @override
  int get hashCode => Object.hash(
    compression,
    duration,
    trim,
    muted,
    geometry,
    isRedrawn,
    estimatedBytes,
  );

  @override
  String toString() =>
      'VideoOutput($compression, $duration, trim: $trim, muted: $muted, '
      '$geometry, ~$estimatedBytes bytes)';
}

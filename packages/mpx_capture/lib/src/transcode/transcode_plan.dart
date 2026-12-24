import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpx_capture/src/job/capture_job.dart';
import 'package:mpx_capture/src/preset/compression_preset.dart';
import 'package:mpx_core/mpx_core.dart';

/// The flat list of instructions a native transcoder runs for one video: a
/// [CompressionPlan] and what the user changed.
///
/// It is derived from an edit recipe, so no native side reads a recipe, and
/// one rule holds on every platform. What each side must do with it is with
/// its wire form (`TranscodePlanEncoder`).
@immutable
final class TranscodePlan {
  const TranscodePlan._({
    required this.compression,
    required this.duration,
    this.trim,
    this.muted = false,
    this.geometry,
    this.overlayPath,
    this.frameRate,
  });

  /// The plan that sends [source] at [preset] with [edits] applied. The step
  /// is the one chosen in [edits], then [preset], then none: the source's own
  /// size and bitrate.
  ///
  /// Samples are copied ([CompressionPlan.passthrough]) when nothing changes
  /// a pixel: no geometry, no overlay, and a source that already fits the
  /// step. A mute or a trim of the end alone does not end that.
  ///
  /// A trim of the start does. A copy cannot begin between two sync frames,
  /// so it would carry the frames back to the one before, hidden from a
  /// viewer but there to be read: what the user cut out must not be sent.
  ///
  /// The recipe's cover and avatar still are not read: they are stills of
  /// their own, not part of the video.
  ///
  /// Throws a [CaptureFailed] with the code
  /// [PreparationFailed.unsupportedEdits] when the recipe holds something no
  /// video export draws yet: colour changes, a cutout, moving content.
  factory TranscodePlan.of(
    SourceVideo source, {
    CompressionPreset? preset,
    PreparationEdits? edits,
  }) {
    final step = edits?.settings.videoStep ?? preset;
    if (edits == null) {
      return TranscodePlan._(
        compression: CompressionPlan.of(source, step: step),
        duration: source.duration,
      );
    }
    final recipe = edits.recipe;
    if (_undrawable(recipe) case final part?) {
      throw CaptureFailed(
        'a video cannot be exported with $part yet',
        code: PreparationFailed.unsupportedEdits,
      );
    }

    // The recipe's own idea of the length may be a rounding away from the
    // probe's, and it may have had none.
    final video = source.duration > Duration.zero
        ? recipe.video?.clampedTo(source.duration)
        : recipe.video;
    final trim = video?.trim;
    final muted = (video?.muted ?? false) && source.hasAudio;
    final geometry = _geometryOn(recipe, source.dimensions);
    final overlayPath = switch (edits.overlay) {
      final overlay? => edits.pathOf(overlay),
      null => null,
    };

    final redrawn = geometry != null || overlayPath != null;
    final cutsStart = trim != null && trim.start > Duration.zero;
    final compression = CompressionPlan.of(
      source.withDimensions(_cut(geometry, source.dimensions)),
      step: step,
      redrawn: redrawn || cutsStart,
    );
    final changed = redrawn || trim != null || muted;
    return TranscodePlan._(
      compression: compression,
      duration: trim?.duration ?? source.duration,
      trim: trim,
      muted: muted,
      geometry: geometry,
      overlayPath: overlayPath,
      frameRate: changed && !compression.passthrough
          ? math.min(maxFrameRate, source.frameRate ?? _unknownFrameRate)
          : null,
    );
  }

  /// The most frames a second an edited video keeps.
  static const double maxFrameRate = 59;

  static const double _unknownFrameRate = 25;

  /// The output's size, its bitrates, and whether the source's samples are
  /// copied. The size is as displayed, after the geometry.
  final CompressionPlan compression;

  /// How long the output plays.
  final Duration duration;

  /// The range of the source that plays, or null for all of it.
  ///
  /// Encoded samples start exactly there; copied ones always start with the
  /// source.
  final VideoTrim? trim;

  /// Whether the source's sound is left out; false when it has none.
  final bool muted;

  /// What is kept of the frame and how it is turned, in pixels of the probed
  /// source ([SourceVideo.dimensions]); null for all of it, upright.
  final GeometryPart? geometry;

  /// The image with alpha that covers the whole upright source, laid over it
  /// before [geometry]; null for none.
  final String? overlayPath;

  /// The most frames a second of an edited output that is encoded: the
  /// source's own up to [maxFrameRate]. Null when nothing was edited or
  /// samples are copied, which leaves the frames as they are.
  final double? frameRate;

  /// Whether the output differs from the source by more than compression.
  bool get isEdited =>
      trim != null || muted || geometry != null || overlayPath != null;

  // The first thing in [recipe] no video export draws yet, by its name.
  static String? _undrawable(EditRecipe recipe) => switch (recipe) {
    EditRecipe(adjust: _?) => 'colour changes',
    EditRecipe(cutout: _?) => 'a cutout',
    EditRecipe(:final entities?)
        when entities.entities.any(
          (entity) => entity is EditEntity$Host && entity.animated,
        ) =>
      'moving content',
    _ => null,
  };

  // The recipe's geometry in the pixels of a source probed as [size]: the
  // editor may have measured the frame another way (a proxy, a player).
  static GeometryPart? _geometryOn(EditRecipe recipe, MediaDimensions size) {
    final geometry = recipe.geometry;
    final made = recipe.source.size;
    if (geometry == null || made == size) return geometry;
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
      other is TranscodePlan &&
      other.compression == compression &&
      other.duration == duration &&
      other.trim == trim &&
      other.muted == muted &&
      other.geometry == geometry &&
      other.overlayPath == overlayPath &&
      other.frameRate == frameRate;

  @override
  int get hashCode => Object.hash(
    compression,
    duration,
    trim,
    muted,
    geometry,
    overlayPath,
    frameRate,
  );

  @override
  String toString() =>
      'TranscodePlan($compression, $duration, trim: $trim, muted: $muted, '
      '$geometry, overlay: ${overlayPath != null}, $frameRate fps)';
}

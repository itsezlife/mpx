import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpx_capture/src/job/capture_job.dart';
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
    this.tone,
    this.geometry,
    this.overlayPath,
    this.frameRate,
  });

  /// The plan that sends [source] at [preset] with [edits] applied. The step
  /// is the one chosen in [edits], then [preset], then none: the source's own
  /// size and bitrate.
  ///
  /// The size, the length and whether samples are copied are the
  /// [VideoOutput]'s, which an editor's estimate shares.
  ///
  /// The recipe's cover and avatar still are not read: they are stills of
  /// their own, not part of the video.
  ///
  /// With an [excerpt] it is the plan of that range alone: everything but the
  /// length is what the whole would get, also what depends on the length. A
  /// source whose samples would be copied has no excerpt, being what would be
  /// seen; that fails with the code [noExcerpt].
  ///
  /// Throws a [CaptureFailed] with the code
  /// [PreparationFailed.unsupportedEdits] when the recipe holds something no
  /// video export draws: a colour tool for stills only (one outside
  /// [VideoTone.support]), a cutout, moving content.
  factory TranscodePlan.of(
    SourceVideo source, {
    CompressionPreset? preset,
    PreparationEdits? edits,
    VideoTrim? excerpt,
  }) {
    final whole = TranscodePlan._whole(source, preset, edits);
    return excerpt == null ? whole : whole._excerpt(excerpt, source);
  }

  factory TranscodePlan._whole(
    SourceVideo source,
    CompressionPreset? preset,
    PreparationEdits? edits,
  ) {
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

    final overlayPath = switch (edits.overlay) {
      final overlay? => edits.pathOf(overlay),
      null => null,
    };
    final output = VideoOutput.of(
      source,
      step: step,
      recipe: recipe,
      overlaid: overlayPath != null,
    );
    final compression = output.compression;
    final changed = output.isRedrawn || output.trim != null || output.muted;
    return TranscodePlan._(
      compression: compression,
      duration: output.duration,
      trim: output.trim,
      muted: output.muted,
      tone: VideoTone.of(recipe.adjust),
      geometry: output.geometry,
      overlayPath: overlayPath,
      frameRate: changed && !compression.passthrough
          ? math.min(maxFrameRate, source.frameRate ?? _unknownFrameRate)
          : null,
    );
  }

  TranscodePlan _excerpt(VideoTrim range, SourceVideo source) {
    final kept = VideoPart(trim: range).clampedTo(source.duration).trim;
    if (compression.passthrough || range.start >= source.duration) {
      throw const CaptureFailed('nothing to see apart', code: noExcerpt);
    }
    final trim = kept ?? VideoTrim(Duration.zero, source.duration);
    return TranscodePlan._(
      compression: compression,
      duration: trim.end - trim.start,
      trim: trim,
      muted: muted,
      tone: tone,
      geometry: geometry,
      overlayPath: overlayPath,
      // A cut is an edit, which needs a rate; the whole may go without.
      frameRate: frameRate ?? source.frameRate ?? _unknownFrameRate,
    );
  }

  /// The code of a [CaptureFailed] for an excerpt there is nothing to see in.
  static const String noExcerpt = 'noExcerpt';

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

  /// How the colours of every frame are changed, first of all that is drawn;
  /// null for not at all.
  final VideoTone? tone;

  /// What is kept of the frame and how it is turned, in pixels of the probed
  /// source ([SourceVideo.dimensions]); null for all of it, upright.
  final GeometryPart? geometry;

  /// The image with alpha that covers the whole upright source, laid over it
  /// after [tone] and before [geometry]; null for none.
  final String? overlayPath;

  /// The most frames a second of an edited output that is encoded: the
  /// source's own up to [maxFrameRate]. Null when nothing was edited or
  /// samples are copied, which leaves the frames as they are.
  final double? frameRate;

  /// Whether the output differs from the source by more than compression.
  bool get isEdited =>
      trim != null ||
      muted ||
      tone != null ||
      geometry != null ||
      overlayPath != null;

  // The first thing in [recipe] no video export draws, by its name.
  static String? _undrawable(EditRecipe recipe) => switch (recipe) {
    EditRecipe(:final adjust?) when VideoTone.support.of(adjust) != adjust =>
      'a colour tool for stills',
    EditRecipe(cutout: _?) => 'a cutout',
    EditRecipe(:final entities?)
        when entities.entities.any(
          (entity) => entity is EditEntity$Host && entity.animated,
        ) =>
      'moving content',
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is TranscodePlan &&
      other.compression == compression &&
      other.duration == duration &&
      other.trim == trim &&
      other.muted == muted &&
      other.tone == tone &&
      other.geometry == geometry &&
      other.overlayPath == overlayPath &&
      other.frameRate == frameRate;

  @override
  int get hashCode => Object.hash(
    compression,
    duration,
    trim,
    muted,
    tone,
    geometry,
    overlayPath,
    frameRate,
  );

  @override
  String toString() =>
      'TranscodePlan($compression, $duration, trim: $trim, muted: $muted, '
      'tone: ${tone != null}, '
      '$geometry, overlay: ${overlayPath != null}, $frameRate fps)';
}

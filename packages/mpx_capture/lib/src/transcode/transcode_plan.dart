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
    this.moving = const [],
    this.movingOffset = Duration.zero,
    this.overlayAbovePath,
    this.picturePath,
    this.frameRate,
  });

  /// The plan that sends [source] at [preset] with [edits] applied. The step
  /// is the one chosen in [edits], then [preset], then none: the source's own
  /// size and bitrate.
  ///
  /// The size, the length and whether samples are copied are the
  /// [VideoOutput]'s, which an editor's estimate shares.
  ///
  /// For a photo that becomes a video [source] is its `MotionPicture.video`:
  /// nothing is probed. With no step chosen it goes at
  /// [CompressionPreset.side854].
  ///
  /// The recipe's cover and avatar still are not read: they are stills of
  /// their own, not part of the video.
  ///
  /// With an [excerpt] it is the plan of that range alone: everything but the
  /// length is what the whole would get, also what depends on the length; it
  /// has no sound, being there to be seen. A
  /// source whose samples would be copied has no excerpt, being what would be
  /// seen; that fails with the code [noExcerpt].
  ///
  /// Throws a [CaptureFailed] with the code
  /// [PreparationFailed.unsupportedEdits] when the recipe holds something no
  /// video export draws: a colour tool for stills only (one outside
  /// [VideoTone.support]), a cutout. With [PreparationFailed.unsupported] when
  /// the frames of [source] would have to be encoded and this device cannot
  /// ([SourceVideo.isEncodable]).
  factory TranscodePlan.of(
    SourceVideo source, {
    CompressionPreset? preset,
    PreparationEdits? edits,
    VideoTrim? excerpt,
  }) {
    final whole = TranscodePlan._whole(source, preset, edits);
    if (!source.isEncodable && !whole.compression.passthrough) {
      throw const CaptureFailed(
        'this device cannot encode the video',
        code: PreparationFailed.unsupported,
      );
    }
    return excerpt == null ? whole : whole._excerpt(excerpt, source);
  }

  factory TranscodePlan._whole(
    SourceVideo source,
    CompressionPreset? preset,
    PreparationEdits? edits,
  ) {
    final motion = edits?.motion;
    final picture = motion?.picture;
    final step =
        edits?.settings.videoStep ??
        preset ??
        (picture == null ? null : CompressionPreset.side854);
    if (edits == null) {
      return TranscodePlan._(
        compression: CompressionPlan.of(source, step: step),
        duration: source.duration,
      );
    }
    final recipe = edits.recipe;
    // The colours of a picture are changed already, with the tools of a still.
    if (_undrawable(recipe, isPainted: picture != null) case final part?) {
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
      overlaid: overlayPath != null || motion != null,
    );
    final compression = output.compression;
    final changed = output.isRedrawn || output.trim != null || output.muted;
    return TranscodePlan._(
      compression: compression,
      duration: output.duration,
      trim: output.trim,
      muted: output.muted,
      tone: picture == null ? VideoTone.of(recipe.adjust) : null,
      geometry: output.geometry,
      overlayPath: overlayPath,
      moving: motion == null
          ? const []
          : _moving(edits, motion, recipe.source.size, source.dimensions),
      overlayAbovePath: switch (motion?.above) {
        final above? => edits.pathOf(above),
        null => null,
      },
      picturePath: picture == null ? null : edits.pathOf(picture.file),
      frameRate: changed && !compression.passthrough
          ? math.min(maxFrameRate, source.frameRate ?? _unknownFrameRate)
          : null,
    );
  }

  // The overlays in the pixels of a source of [size]; the recipe is over one
  // of [made].
  static List<TranscodeOverlay> _moving(
    PreparationEdits edits,
    EditMotion motion,
    MediaDimensions made,
    MediaDimensions size,
  ) {
    final x = size.width / made.width;
    final y = size.height / made.height;
    return List.unmodifiable([
      for (final overlay in motion.overlays)
        TranscodeOverlay(
          path: edits.pathOf(overlay.loop),
          period: overlay.period,
          frameRate: overlay.frameRate,
          center: SourcePoint(overlay.center.x * x, overlay.center.y * y),
          size: SourceSize(overlay.size.width * x, overlay.size.height * y),
          angle: overlay.angle,
          mirrored: overlay.mirrored,
        ),
    ]);
  }

  TranscodePlan _excerpt(VideoTrim part, SourceVideo source) {
    final kept = VideoPart(trim: part).clampedTo(source.duration).trim;
    if (compression.passthrough || part.start >= source.duration) {
      throw const CaptureFailed('nothing to see apart', code: noExcerpt);
    }
    final range = kept ?? VideoTrim(Duration.zero, source.duration);
    // A photo has no range: its frames differ by what moves alone.
    final trim = picturePath == null ? range : null;
    final begun = this.trim?.start ?? Duration.zero;
    return TranscodePlan._(
      compression: compression,
      duration: range.end - range.start,
      trim: trim,
      muted: true,
      tone: tone,
      geometry: geometry,
      overlayPath: overlayPath,
      moving: moving,
      movingOffset: moving.isEmpty || range.start < begun
          ? Duration.zero
          : range.start - begun,
      overlayAbovePath: overlayAbovePath,
      picturePath: picturePath,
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

  /// The loops laid over that, the lowest first; empty for none.
  final List<TranscodeOverlay> moving;

  /// How long those have played in the first frame of the output: zero, but in
  /// an excerpt, which shows them as the whole does at that place.
  final Duration movingOffset;

  /// The image laid over those, as [overlayPath] is; null for none.
  final String? overlayAbovePath;

  /// The image every frame begins as, for a photo that becomes a video; null
  /// for a video, whose frames are its own. [tone] and [overlayPath] are null
  /// beside it, being in it.
  final String? picturePath;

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
      overlayPath != null ||
      moving.isNotEmpty;

  // The first thing in [recipe] no video export draws, by its name.
  static String? _undrawable(EditRecipe recipe, {required bool isPainted}) =>
      switch (recipe) {
        EditRecipe(:final adjust?)
            when !isPainted && VideoTone.support.of(adjust) != adjust =>
          'a colour tool for stills',
        EditRecipe(cutout: _?) => 'a cutout',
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
      listEquals(other.moving, moving) &&
      other.movingOffset == movingOffset &&
      other.overlayAbovePath == overlayAbovePath &&
      other.picturePath == picturePath &&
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
    Object.hashAll(moving),
    movingOffset,
    overlayAbovePath,
    picturePath,
    frameRate,
  );

  @override
  String toString() =>
      'TranscodePlan($compression, $duration, trim: $trim, muted: $muted, '
      'tone: ${tone != null}, '
      '$geometry, overlay: ${overlayPath != null}, '
      'moving: ${moving.length}, above: ${overlayAbovePath != null}, '
      'picture: ${picturePath != null}, $frameRate fps)';
}

/// A loop a native transcoder lays over the frames: a [MovingOverlay] with the
/// path of its file, in pixels of the probed source.
@immutable
final class TranscodeOverlay {
  /// Places the loop at [path].
  const TranscodeOverlay({
    required this.path,
    required this.period,
    required this.frameRate,
    required this.center,
    required this.size,
    required this.angle,
    required this.mirrored,
  });

  /// The file of its frames, a [FrameLoop].
  final String path;

  /// When it begins again.
  final Duration period;

  /// Its frames a second.
  final int frameRate;

  /// The middle of its box.
  final SourcePoint center;

  /// The size of its box before the turn.
  final SourceSize size;

  /// The turn of the box about [center].
  final EditAngle angle;

  /// Whether the frames are flipped left to right, before the turn.
  final bool mirrored;

  @override
  bool operator ==(Object other) =>
      other is TranscodeOverlay &&
      other.path == path &&
      other.period == period &&
      other.frameRate == frameRate &&
      other.center == center &&
      other.size == size &&
      other.angle == angle &&
      other.mirrored == mirrored;

  @override
  int get hashCode =>
      Object.hash(path, period, frameRate, center, size, angle, mirrored);

  @override
  String toString() =>
      'TranscodeOverlay($period at $frameRate, $center, $size)';
}

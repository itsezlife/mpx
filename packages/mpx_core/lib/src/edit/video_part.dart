import 'package:meta/meta.dart';
import 'package:mpx_core/src/edit/recipe_keys.dart';

/// What of a video plays, and which picture stands for it.
///
/// How well it is compressed is not here: the quality step is an export
/// setting, and choosing one does not make a video edited.
///
/// Whether a trim cuts anything depends on the video's length, so it is asked
/// with it: [clampedTo]. An edit recipe asks at construction.
@immutable
final class VideoPart {
  /// Creates the part.
  const VideoPart({
    this.trim,
    this.muted = false,
    this.cover,
    this.avatarStart,
  });

  /// The range that plays, or null for the whole video.
  final VideoTrim? trim;

  /// Whether the sound is left out. What a silent video is sent as is the
  /// host's rule.
  final bool muted;

  /// The chosen cover, or null when none was chosen.
  final VideoCover? cover;

  /// The time of the still an avatar video opens on; null outside an avatar.
  final Duration? avatarStart;

  /// Whether nothing is changed.
  bool get isIdentity =>
      trim == null && !muted && cover == null && avatarStart == null;

  /// The file the part uses, if any.
  Set<RecipeAssetId> get assets => switch (cover) {
    VideoCover$Image(:final asset) => {asset},
    VideoCover$Frame() || null => const {},
  };

  /// This part on a video of [duration]: every time inside it, and no trim
  /// when the trim leaves the whole video (or lies past its end).
  VideoPart clampedTo(Duration duration) {
    Duration inside(Duration time) => switch (time) {
      _ when time < Duration.zero => Duration.zero,
      _ when time > duration => duration,
      _ => time,
    };
    return VideoPart(
      trim: switch (trim) {
        VideoTrim(:final start, :final end)
            when start < duration &&
                (start > Duration.zero || end < duration) =>
          VideoTrim(start, inside(end)),
        _ => null,
      },
      muted: muted,
      cover: switch (cover) {
        VideoCover$Frame(:final time) => VideoCover.frame(inside(time)),
        final other => other,
      },
      avatarStart: switch (avatarStart) {
        final time? => inside(time),
        null => null,
      },
    );
  }

  /// This part playing [trim], or the whole video when null.
  VideoPart withTrim(VideoTrim? trim) => VideoPart(
    trim: trim,
    muted: muted,
    cover: cover,
    avatarStart: avatarStart,
  );

  /// This part with its sound off or on.
  VideoPart withMuted({required bool muted}) => VideoPart(
    trim: trim,
    muted: muted,
    cover: cover,
    avatarStart: avatarStart,
  );

  /// This part with [cover], or with none chosen when null.
  VideoPart withCover(VideoCover? cover) => VideoPart(
    trim: trim,
    muted: muted,
    cover: cover,
    avatarStart: avatarStart,
  );

  /// This part with an avatar's still at [avatarStart], or without one.
  VideoPart withAvatarStart(Duration? avatarStart) => VideoPart(
    trim: trim,
    muted: muted,
    cover: cover,
    avatarStart: avatarStart,
  );

  @override
  bool operator ==(Object other) =>
      other is VideoPart &&
      other.trim == trim &&
      other.muted == muted &&
      other.cover == cover &&
      other.avatarStart == avatarStart;

  @override
  int get hashCode => Object.hash(trim, muted, cover, avatarStart);

  @override
  String toString() =>
      'VideoPart(trim: $trim, muted: $muted, cover: $cover, '
      'avatarStart: $avatarStart)';
}

/// The range of a video that plays, in the source's time.
@immutable
final class VideoTrim {
  /// Creates the range; throws an [ArgumentError] when it starts before 0 or
  /// has no length. The least and the greatest length are the editor's limits.
  VideoTrim(this.start, this.end) {
    if (start < Duration.zero || end <= start) {
      throw ArgumentError('Not a range: $start to $end');
    }
  }

  /// Where it starts.
  final Duration start;

  /// Where it ends.
  final Duration end;

  /// How long it plays.
  Duration get duration => end - start;

  @override
  bool operator ==(Object other) =>
      other is VideoTrim && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'VideoTrim($start to $end)';
}

/// The picture shown for a video before it plays.
@immutable
sealed class VideoCover {
  const VideoCover();

  /// The frame at [time] of the source.
  const factory VideoCover.frame(Duration time) = VideoCover$Frame;

  /// The picture in the file [asset].
  const factory VideoCover.image(RecipeAssetId asset) = VideoCover$Image;
}

/// See [VideoCover.frame].
final class VideoCover$Frame extends VideoCover {
  /// Creates the cover.
  const VideoCover$Frame(this.time);

  /// The time of the frame in the source.
  final Duration time;

  @override
  bool operator ==(Object other) =>
      other is VideoCover$Frame && other.time == time;

  @override
  int get hashCode => Object.hash(VideoCover$Frame, time);

  @override
  String toString() => 'VideoCover.frame($time)';
}

/// See [VideoCover.image].
final class VideoCover$Image extends VideoCover {
  /// Creates the cover.
  const VideoCover$Image(this.asset);

  /// The file of the picture.
  final RecipeAssetId asset;

  @override
  bool operator ==(Object other) =>
      other is VideoCover$Image && other.asset == asset;

  @override
  int get hashCode => Object.hash(VideoCover$Image, asset);

  @override
  String toString() => 'VideoCover.image(${asset.value})';
}

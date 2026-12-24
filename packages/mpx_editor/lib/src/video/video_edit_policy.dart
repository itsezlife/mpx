import 'package:flutter/foundation.dart';
import 'package:mpx_editor/src/policy/edit_environment.dart';
import 'package:mpx_editor/src/video/video_ladder.dart';

/// How the video tools answer to the user. Every cell is a host's to change.
///
/// | | [$Android] | [$IOS] |
/// | --- | --- | --- |
/// | [minTrim] | none | 1 s |
/// | [trimFrom] | any length | 1.5 s |
/// | [seekInterval] | 100 ms | none |
/// | [zoomHold] | no zoom | 250 ms |
/// | [previewLength] | 5 s | 15 s |
/// | [ladder] | 480 / 854 / 1280 / 1920 | 480 / 640 / 848 / 1280 / 1920 |
///
/// macOS shares [$IOS]. Elsewhere a video is not edited.
@immutable
final class VideoEditPolicy {
  /// Creates a policy; the defaults are [$Android]'s.
  const VideoEditPolicy({
    this.minTrim = Duration.zero,
    this.trimFrom = Duration.zero,
    this.seekInterval = const Duration(milliseconds: 100),
    this.zoomHold,
    this.handleSlop = 16,
    this.playSlop = 8,
    this.coverFrom = const Duration(seconds: 20),
    this.uploadMargin = 1.1,
    this.previewLength = const Duration(seconds: 5),
    this.ladder = VideoLadder.$Android,
  });

  /// Android's behaviour. A device fast enough to follow every seek takes a
  /// [seekInterval] of zero.
  static const VideoEditPolicy $Android = VideoEditPolicy();

  /// iOS's and macOS's behaviour.
  static const VideoEditPolicy $IOS = VideoEditPolicy(
    minTrim: Duration(seconds: 1),
    trimFrom: Duration(milliseconds: 1500),
    seekInterval: Duration.zero,
    zoomHold: Duration(milliseconds: 250),
    previewLength: Duration(seconds: 15),
    ladder: VideoLadder.$IOS,
  );

  /// The preset for [environment], or null where a video is not edited: it
  /// then goes as it is.
  static VideoEditPolicy? forEnvironment(EditEnvironment environment) =>
      switch (environment.platform) {
        EditPlatform.android => $Android,
        EditPlatform.iOS || EditPlatform.macOS => $IOS,
        EditPlatform.desktop || EditPlatform.web => null,
      };

  /// The shortest a trim leaves where the scenario has no bound of its own;
  /// one frame always stays.
  final Duration minTrim;

  /// The length from which a video can be trimmed. One longer than the
  /// scenario allows always can.
  final Duration trimFrom;

  /// The least time between two seeks while a handle is held; zero to follow
  /// every move.
  final Duration seekInterval;

  /// How long a handle is held still before the strip zooms in around it;
  /// null for never.
  final Duration? zoomHold;

  /// How far beside a trim handle a pointer still takes it, in logical
  /// pixels.
  final double handleSlop;

  /// The same for the play handle.
  final double playSlop;

  /// The length from which a cover can be chosen, where the host has covers.
  final Duration coverFrom;

  /// What an encoded video's estimated size is multiplied by before it is held
  /// against the upload limit. An encoder overshoots its bitrate by a few
  /// percent, more in a short video, and a file over the limit would be refused
  /// only after the wait. A copied video is held as estimated.
  final double uploadMargin;

  /// How much of the video is shown in a quality the user chooses; null to
  /// show none. See `VideoQualityPreview`.
  final Duration? previewLength;

  /// The quality steps.
  final VideoLadder ladder;

  /// This policy with the given fields replaced; [withoutZoom] drops
  /// [zoomHold], [withoutPreview] drops [previewLength].
  VideoEditPolicy copyWith({
    Duration? minTrim,
    Duration? trimFrom,
    Duration? seekInterval,
    Duration? zoomHold,
    bool withoutZoom = false,
    double? handleSlop,
    double? playSlop,
    Duration? coverFrom,
    double? uploadMargin,
    Duration? previewLength,
    bool withoutPreview = false,
    VideoLadder? ladder,
  }) => VideoEditPolicy(
    minTrim: minTrim ?? this.minTrim,
    trimFrom: trimFrom ?? this.trimFrom,
    seekInterval: seekInterval ?? this.seekInterval,
    zoomHold: withoutZoom ? null : zoomHold ?? this.zoomHold,
    handleSlop: handleSlop ?? this.handleSlop,
    playSlop: playSlop ?? this.playSlop,
    coverFrom: coverFrom ?? this.coverFrom,
    uploadMargin: uploadMargin ?? this.uploadMargin,
    previewLength: withoutPreview ? null : previewLength ?? this.previewLength,
    ladder: ladder ?? this.ladder,
  );

  @override
  bool operator ==(Object other) =>
      other is VideoEditPolicy &&
      other.minTrim == minTrim &&
      other.trimFrom == trimFrom &&
      other.seekInterval == seekInterval &&
      other.zoomHold == zoomHold &&
      other.handleSlop == handleSlop &&
      other.playSlop == playSlop &&
      other.coverFrom == coverFrom &&
      other.uploadMargin == uploadMargin &&
      other.previewLength == previewLength &&
      other.ladder == ladder;

  @override
  int get hashCode => Object.hash(
    minTrim,
    trimFrom,
    seekInterval,
    zoomHold,
    handleSlop,
    playSlop,
    coverFrom,
    uploadMargin,
    previewLength,
    ladder,
  );
}

/// What a scenario and the host allow of a video.
@immutable
final class VideoEditLimits {
  /// Creates the limits; without arguments the whole video may go, with its
  /// sound, at any size.
  const VideoEditLimits({
    this.minDuration = Duration.zero,
    this.maxDuration,
    this.alwaysMuted = false,
    this.uploadLimit,
    this.hasCover = false,
    this.hasAvatarStart = false,
  });

  /// The shortest a video may be cut to; zero leaves it to
  /// [VideoEditPolicy.minTrim]. A video that is shorter already goes whole.
  final Duration minDuration;

  /// The longest a video may be; null when the whole of it may go. A longer
  /// one opens cut to its first part.
  final Duration? maxDuration;

  /// Whether the video goes without its sound, whatever the user chose.
  final bool alwaysMuted;

  /// The largest file the host takes, in bytes; null without a bound.
  final int? uploadLimit;

  /// Whether the host shows covers where this video goes.
  final bool hasCover;

  /// Whether the play handle chooses the still an avatar opens on.
  final bool hasAvatarStart;

  @override
  bool operator ==(Object other) =>
      other is VideoEditLimits &&
      other.minDuration == minDuration &&
      other.maxDuration == maxDuration &&
      other.alwaysMuted == alwaysMuted &&
      other.uploadLimit == uploadLimit &&
      other.hasCover == hasCover &&
      other.hasAvatarStart == hasAvatarStart;

  @override
  int get hashCode => Object.hash(
    minDuration,
    maxDuration,
    alwaysMuted,
    uploadLimit,
    hasCover,
    hasAvatarStart,
  );
}

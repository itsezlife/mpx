import 'package:flutter/foundation.dart';
import 'package:mpx_editor/src/policy/edit_environment.dart';
import 'package:mpx_editor/src/video/video_ladder.dart';
import 'package:mpx_editor/src/video/video_playback.dart';

/// How the video tools answer to the user. Every cell is a host's to change.
///
/// | | [$Android] | [$IOS] | [$Desktop] |
/// | --- | --- | --- | --- |
/// | [minTrim] | none | 1 s | 1 s |
/// | [trimFrom] | any length | 1.5 s | 1.5 s |
/// | [leastKept] | none | none | 15 |
/// | [seekInterval] | none | none | 120 ms |
/// | [zoomHold] | no zoom | 250 ms | no zoom |
/// | [handleSlop], [handleInside], [handleShare] | 16, 16, all | 16, 16, all | 23, 12, a third |
/// | [playSlop] | 8 | 8 | none |
/// | [movesRange] | no | no | yes |
/// | [coversByHead] | no | no | yes |
/// | [coverFrom] | 20 s | 20 s | any length |
/// | [clickSlop] | no click | no click | 10 |
/// | [keepsQualityOpen] | no | no | yes |
/// | [previewLength] | 5 s | 15 s | 15 s |
/// | [previewsStill] | yes | yes | no |
/// | [frameRest] | 400 ms | 400 ms | 400 ms |
/// | [playback], [avatarPlayback] | [VideoPlayback]'s own table | | |
/// | [ladder] | 480 / 854 / 1280 / 1920 | 480 / 640 / 848 / 1280 / 1920 | as iOS |
///
/// macOS has [$Desktop]. Elsewhere a video is not edited.
@immutable
final class VideoEditPolicy {
  /// Creates a policy; the defaults are [$Android]'s.
  const VideoEditPolicy({
    this.minTrim = Duration.zero,
    this.trimFrom = Duration.zero,
    this.seekInterval = Duration.zero,
    this.zoomHold,
    this.leastKept = 0,
    this.handleSlop = 16,
    this.handleInside,
    this.handleShare = 1,
    this.playSlop = 8,
    this.movesRange = false,
    this.coversByHead = false,
    this.coverFrom = const Duration(seconds: 20),
    this.uploadMargin = 1.1,
    this.clickSlop,
    this.keepsQualityOpen = false,
    this.previewLength = const Duration(seconds: 5),
    this.previewsStill = true,
    this.frameRest = const Duration(milliseconds: 400),
    this.ladder = VideoLadder.$Android,
    this.playback = VideoPlayback.$Android,
    this.avatarPlayback = VideoPlayback.$Avatar,
  });

  /// Android's behaviour.
  static const VideoEditPolicy $Android = VideoEditPolicy();

  /// iOS's behaviour.
  static const VideoEditPolicy $IOS = VideoEditPolicy(
    minTrim: Duration(seconds: 1),
    trimFrom: Duration(milliseconds: 1500),
    seekInterval: Duration.zero,
    zoomHold: Duration(milliseconds: 250),
    previewLength: Duration(seconds: 15),
    ladder: VideoLadder.$IOS,
    playback: VideoPlayback.$IOS,
    avatarPlayback: VideoPlayback.$AvatarOnIOS,
  );

  /// The behaviour in a window, for a pointer: a press anywhere on the
  /// timeline takes something, and the play handle chooses the cover.
  static const VideoEditPolicy $Desktop = VideoEditPolicy(
    minTrim: Duration(seconds: 1),
    trimFrom: Duration(milliseconds: 1500),
    leastKept: 15,
    seekInterval: Duration(milliseconds: 120),
    handleSlop: 23,
    handleInside: 12,
    handleShare: 1 / 3,
    playSlop: 0,
    movesRange: true,
    coversByHead: true,
    coverFrom: Duration.zero,
    clickSlop: 10,
    keepsQualityOpen: true,
    previewLength: Duration(seconds: 15),
    previewsStill: false,
    ladder: VideoLadder.$IOS,
    playback: VideoPlayback.$Desktop,
    avatarPlayback: VideoPlayback.$Desktop,
  );

  /// The preset for [environment], or null where a video is not edited: it
  /// then goes as it is.
  static VideoEditPolicy? forEnvironment(EditEnvironment environment) =>
      switch (environment.platform) {
        EditPlatform.android => $Android,
        EditPlatform.iOS => $IOS,
        EditPlatform.macOS => $Desktop,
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

  /// The least a drag leaves on the timeline, in logical pixels: with a long
  /// video [minTrim] is too narrow there to take hold of.
  final double leastKept;

  /// How far beside a trim handle a pointer still takes it, in logical
  /// pixels: from the end it cuts at outwards, and inwards too where
  /// [handleInside] is null.
  final double handleSlop;

  /// The same from the end inwards.
  final double? handleInside;

  /// How much of what is kept a trim handle takes from inside at the most, so
  /// that something between the two is left for the play handle.
  final double handleShare;

  /// How far beside the play handle a pointer takes it where it is; zero for
  /// one that always comes to the pointer.
  final double playSlop;

  /// Whether a press beside what is kept brings it there, as long as it is.
  final bool movesRange;

  /// Whether the play handle chooses the cover where it is let go, where the
  /// host has covers and the video goes with its sound.
  final bool coversByHead;

  /// The length from which a cover can be chosen, where the host has covers.
  final Duration coverFrom;

  /// What an encoded video's estimated size is multiplied by before it is held
  /// against the upload limit. An encoder overshoots its bitrate by a few
  /// percent, more in a short video, and a file over the limit would be refused
  /// only after the wait. A copied video is held as estimated.
  final double uploadMargin;

  /// How far a pointer may go, in logical pixels, in a click on the picture
  /// that plays or pauses the video; null where a click does nothing. It holds
  /// for skins that have such a click: the window form's.
  final double? clickSlop;

  /// Whether the quality steps are always at hand: one that is chosen is shown
  /// without `VideoEditController.openQuality`, until something else is
  /// changed.
  final bool keepsQualityOpen;

  /// How much of the video is shown in a quality the user chooses; null to
  /// show none. See `VideoQualityPreview`.
  final Duration? previewLength;

  /// Whether the frame the video stands on is shown in the chosen quality
  /// first, which takes a fraction of the time, while [previewLength] of it is
  /// made. Not where the steps are always at hand: the video plays on there.
  final bool previewsStill;

  /// How long a paused video stands on a frame before that is read for the
  /// colours, while none are changed yet: read at every stop of a finger on
  /// the timeline, it would take the decoder from the seeks.
  final Duration frameRest;

  /// The quality steps.
  final VideoLadder ladder;

  /// When the video plays and when it stands.
  final VideoPlayback playback;

  /// The same for a video that becomes an avatar
  /// ([VideoEditLimits.hasAvatarStart]).
  final VideoPlayback avatarPlayback;

  /// This policy with the given fields replaced; [withoutZoom] drops
  /// [zoomHold], [withoutPreview] drops [previewLength],
  /// [withoutClick] drops [clickSlop].
  VideoEditPolicy copyWith({
    Duration? minTrim,
    Duration? trimFrom,
    Duration? seekInterval,
    Duration? zoomHold,
    bool withoutZoom = false,
    double? leastKept,
    double? handleSlop,
    double? handleInside,
    double? handleShare,
    double? playSlop,
    bool? movesRange,
    bool? coversByHead,
    Duration? coverFrom,
    double? uploadMargin,
    double? clickSlop,
    bool withoutClick = false,
    bool? keepsQualityOpen,
    Duration? previewLength,
    bool? previewsStill,
    bool withoutPreview = false,
    Duration? frameRest,
    VideoLadder? ladder,
    VideoPlayback? playback,
    VideoPlayback? avatarPlayback,
  }) => VideoEditPolicy(
    minTrim: minTrim ?? this.minTrim,
    trimFrom: trimFrom ?? this.trimFrom,
    seekInterval: seekInterval ?? this.seekInterval,
    zoomHold: withoutZoom ? null : zoomHold ?? this.zoomHold,
    leastKept: leastKept ?? this.leastKept,
    handleSlop: handleSlop ?? this.handleSlop,
    handleInside: handleInside ?? this.handleInside,
    handleShare: handleShare ?? this.handleShare,
    playSlop: playSlop ?? this.playSlop,
    movesRange: movesRange ?? this.movesRange,
    coversByHead: coversByHead ?? this.coversByHead,
    coverFrom: coverFrom ?? this.coverFrom,
    uploadMargin: uploadMargin ?? this.uploadMargin,
    clickSlop: withoutClick ? null : clickSlop ?? this.clickSlop,
    keepsQualityOpen: keepsQualityOpen ?? this.keepsQualityOpen,
    previewLength: withoutPreview ? null : previewLength ?? this.previewLength,
    previewsStill: previewsStill ?? this.previewsStill,
    frameRest: frameRest ?? this.frameRest,
    ladder: ladder ?? this.ladder,
    playback: playback ?? this.playback,
    avatarPlayback: avatarPlayback ?? this.avatarPlayback,
  );

  @override
  bool operator ==(Object other) =>
      other is VideoEditPolicy &&
      other.minTrim == minTrim &&
      other.trimFrom == trimFrom &&
      other.seekInterval == seekInterval &&
      other.zoomHold == zoomHold &&
      other.leastKept == leastKept &&
      other.handleSlop == handleSlop &&
      other.handleInside == handleInside &&
      other.handleShare == handleShare &&
      other.playSlop == playSlop &&
      other.movesRange == movesRange &&
      other.coversByHead == coversByHead &&
      other.coverFrom == coverFrom &&
      other.uploadMargin == uploadMargin &&
      other.clickSlop == clickSlop &&
      other.keepsQualityOpen == keepsQualityOpen &&
      other.previewLength == previewLength &&
      other.previewsStill == previewsStill &&
      other.frameRest == frameRest &&
      other.ladder == ladder &&
      other.playback == playback &&
      other.avatarPlayback == avatarPlayback;

  @override
  int get hashCode => Object.hash(
    minTrim,
    trimFrom,
    seekInterval,
    zoomHold,
    leastKept,
    handleSlop,
    handleInside,
    handleShare,
    playSlop,
    movesRange,
    coversByHead,
    coverFrom,
    uploadMargin,
    clickSlop,
    keepsQualityOpen,
    Object.hash(previewLength, previewsStill),
    frameRest,
    ladder,
    playback,
    avatarPlayback,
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

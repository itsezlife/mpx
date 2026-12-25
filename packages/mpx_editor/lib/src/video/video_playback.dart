import 'package:flutter/foundation.dart';

/// What the video itself does as the user goes about the editor: whether it
/// plays, stands or goes on. A value for each [VideoPlaybackEvent]; one that is
/// not there leaves the video as it is.
///
/// | | [$Android] | [$IOS] | [$Desktop] | [$Avatar], [$AvatarOnIOS] |
/// | --- | --- | --- | --- | --- |
/// | [VideoPlaybackEvent.opened] | keep | keep | restart | keep |
/// | [VideoPlaybackEvent.toolEntered] | play | restart | keep | play |
/// | [VideoPlaybackEvent.toolLeft] | keep | pause | keep | keep |
/// | [VideoPlaybackEvent.contentOpened] | pause | keep | keep | pause, keep |
/// | [VideoPlaybackEvent.contentClosed] | play | keep | keep | play, keep |
/// | [VideoPlaybackEvent.coverClosed] | pause | pause | resume | pause |
/// | [VideoPlaybackEvent.trimmed] | pause | pause | resume | play |
/// | [VideoPlaybackEvent.scrubbed] | resume | resume | resume | play |
/// | [VideoPlaybackEvent.muted] | keep | play | keep | keep |
/// | [VideoPlaybackEvent.qualityChosen] | pause | pause | keep | keep |
/// | [VideoPlaybackEvent.qualityShown] | keep | play | keep | keep |
/// | [VideoPlaybackEvent.qualityClosed] | pause | pause | keep | keep |
/// | [isSilentInTools] | no | yes | no | yes |
///
/// A video stands for as long as a handle is held or a cover is chosen, on
/// every platform.
@immutable
final class VideoPlayback {
  /// Creates the behaviour.
  const VideoPlayback(this.answers, {this.isSilentInTools = false});

  /// Android's behaviour: a tool plays the video, and it plays on after it.
  static const VideoPlayback $Android = VideoPlayback({
    VideoPlaybackEvent.toolEntered: VideoPlaybackAnswer.play,
    VideoPlaybackEvent.contentOpened: VideoPlaybackAnswer.pause,
    VideoPlaybackEvent.contentClosed: VideoPlaybackAnswer.play,
    VideoPlaybackEvent.coverClosed: VideoPlaybackAnswer.pause,
    VideoPlaybackEvent.trimmed: VideoPlaybackAnswer.pause,
    VideoPlaybackEvent.scrubbed: VideoPlaybackAnswer.resume,
    VideoPlaybackEvent.qualityChosen: VideoPlaybackAnswer.pause,
    VideoPlaybackEvent.qualityClosed: VideoPlaybackAnswer.pause,
  });

  /// iOS's behaviour: a tool plays what is kept from its start, without a
  /// sound, and the video stands after it.
  static const VideoPlayback $IOS = VideoPlayback({
    VideoPlaybackEvent.toolEntered: VideoPlaybackAnswer.restart,
    VideoPlaybackEvent.toolLeft: VideoPlaybackAnswer.pause,
    VideoPlaybackEvent.coverClosed: VideoPlaybackAnswer.pause,
    VideoPlaybackEvent.trimmed: VideoPlaybackAnswer.pause,
    VideoPlaybackEvent.scrubbed: VideoPlaybackAnswer.resume,
    VideoPlaybackEvent.muted: VideoPlaybackAnswer.play,
    VideoPlaybackEvent.qualityChosen: VideoPlaybackAnswer.pause,
    VideoPlaybackEvent.qualityShown: VideoPlaybackAnswer.play,
    VideoPlaybackEvent.qualityClosed: VideoPlaybackAnswer.pause,
  }, isSilentInTools: true);

  /// The behaviour in a window: it plays from the start on, until the user
  /// pauses it.
  static const VideoPlayback $Desktop = VideoPlayback({
    VideoPlaybackEvent.opened: VideoPlaybackAnswer.restart,
    VideoPlaybackEvent.coverClosed: VideoPlaybackAnswer.resume,
    VideoPlaybackEvent.trimmed: VideoPlaybackAnswer.resume,
    VideoPlaybackEvent.scrubbed: VideoPlaybackAnswer.resume,
  });

  /// For a video that becomes an avatar, which is always seen moving.
  static const VideoPlayback $Avatar = VideoPlayback({
    VideoPlaybackEvent.toolEntered: VideoPlaybackAnswer.play,
    VideoPlaybackEvent.contentOpened: VideoPlaybackAnswer.pause,
    VideoPlaybackEvent.contentClosed: VideoPlaybackAnswer.play,
    VideoPlaybackEvent.coverClosed: VideoPlaybackAnswer.pause,
    VideoPlaybackEvent.trimmed: VideoPlaybackAnswer.play,
    VideoPlaybackEvent.scrubbed: VideoPlaybackAnswer.play,
  }, isSilentInTools: true);

  /// As [$Avatar]; the host's content does not hold it.
  static const VideoPlayback $AvatarOnIOS = VideoPlayback({
    VideoPlaybackEvent.toolEntered: VideoPlaybackAnswer.play,
    VideoPlaybackEvent.coverClosed: VideoPlaybackAnswer.pause,
    VideoPlaybackEvent.trimmed: VideoPlaybackAnswer.play,
    VideoPlaybackEvent.scrubbed: VideoPlaybackAnswer.play,
  }, isSilentInTools: true);

  /// What the video does; see [answerTo].
  final Map<VideoPlaybackEvent, VideoPlaybackAnswer> answers;

  /// Whether the video has no sound while a tool or the quality steps are open.
  /// What is sent has it.
  final bool isSilentInTools;

  /// What the video does at [event].
  VideoPlaybackAnswer answerTo(VideoPlaybackEvent event) =>
      answers[event] ?? VideoPlaybackAnswer.keep;

  /// This behaviour with other [answers] to the events they name.
  VideoPlayback copyWith({
    Map<VideoPlaybackEvent, VideoPlaybackAnswer> answers = const {},
    bool? isSilentInTools,
  }) => VideoPlayback({
    ...this.answers,
    ...answers,
  }, isSilentInTools: isSilentInTools ?? this.isSilentInTools);

  @override
  bool operator ==(Object other) =>
      other is VideoPlayback &&
      other.isSilentInTools == isSilentInTools &&
      VideoPlaybackEvent.values.every(
        (event) => other.answerTo(event) == answerTo(event),
      );

  @override
  int get hashCode => Object.hash(
    isSilentInTools,
    Object.hashAll(VideoPlaybackEvent.values.map(answerTo)),
  );
}

/// What may change whether the video plays.
enum VideoPlaybackEvent {
  /// An editor that rests in a tool was opened.
  opened,

  /// A tool over the picture was entered: the crop, the colours, the drawing.
  /// Not from another one, and not the timeline's own, which lie beside it.
  toolEntered,

  /// The last of them was left, accepted or not.
  toolLeft,

  /// The host is asked for a sticker or a photo.
  contentOpened,

  /// It answered, with something or nothing.
  contentClosed,

  /// The choice of a cover ended, with one or without.
  coverClosed,

  /// An end of what is kept, or all of it, was let go.
  trimmed,

  /// The play handle was let go.
  scrubbed,

  /// The sound was turned off.
  muted,

  /// The quality steps were opened, or another one was chosen in them.
  qualityChosen,

  /// The picture is in the quality chosen there.
  qualityShown,

  /// The quality steps were closed.
  qualityClosed,
}

/// What the video does at a [VideoPlaybackEvent].
enum VideoPlaybackAnswer {
  /// Nothing.
  keep,

  /// Plays from where it is.
  play,

  /// Plays from the start of what is kept.
  restart,

  /// Plays if it did before it was held.
  resume,

  /// Stands where it is.
  pause,
}

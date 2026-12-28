import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// What a pointer holds on the timeline.
enum VideoHandle {
  /// Where the video starts.
  start,

  /// Where it ends.
  end,

  /// Where it plays.
  play,

  /// All that is kept, held about its middle (`VideoEditPolicy.movesRange`).
  range,
}

/// What the video tools are at, for the controls: it changes with what the
/// user did, not with playback (`VideoEditController.playhead` does).
@immutable
final class VideoEditState {
  /// Creates the state.
  const VideoEditState({
    required this.part,
    required this.range,
    required this.window,
    required this.phase,
    required this.canTrim,
    required this.canMute,
    required this.isMuted,
    required this.canCover,
    required this.quality,
    required this.output,
    required this.refusal,
  });

  /// The changes as the recipe keeps them, or null when there are none. It
  /// follows a handle that is held.
  final VideoPart? part;

  /// The range that plays: the trim, or the whole video.
  final VideoTrim range;

  /// The time the strip shows: the whole video, or, while a held handle
  /// zooms in, a short time around it.
  final VideoTrim window;

  /// What is going on.
  final VideoEditPhase phase;

  /// Whether the trim handles can be moved.
  final bool canTrim;

  /// Whether the sound is the user's to turn off.
  final bool canMute;

  /// Whether the video goes without its sound.
  final bool isMuted;

  /// Whether a cover can be chosen.
  final bool canCover;

  /// The quality control.
  final VideoQuality quality;

  /// What sending the video now makes of it: the frame's size, the length and
  /// about how many bytes.
  final VideoOutput output;

  /// Why finishing would be refused now, or null when it would not.
  final VideoEditRefusal? refusal;

  /// Whether the strip is zoomed in.
  bool isZoomedIn(Duration duration) =>
      window.start > Duration.zero || window.end < duration;

  @override
  bool operator ==(Object other) =>
      other is VideoEditState &&
      other.part == part &&
      other.range == range &&
      other.window == window &&
      other.phase == phase &&
      other.canTrim == canTrim &&
      other.canMute == canMute &&
      other.isMuted == isMuted &&
      other.canCover == canCover &&
      other.quality == quality &&
      other.output == output &&
      other.refusal == refusal;

  @override
  int get hashCode => Object.hash(
    part,
    range,
    window,
    phase,
    canTrim,
    canMute,
    isMuted,
    canCover,
    quality,
    output,
    refusal,
  );

  @override
  String toString() =>
      'VideoEditState($phase, $range, muted: $isMuted, $quality, $output, '
      'refusal: $refusal)';
}

/// What goes on in the video tools.
@immutable
sealed class VideoEditPhase {
  const VideoEditPhase();
}

/// Nothing: every command is taken.
final class VideoEditPhase$Idle extends VideoEditPhase {
  /// Creates the phase.
  const VideoEditPhase$Idle();

  @override
  bool operator ==(Object other) => other is VideoEditPhase$Idle;

  @override
  int get hashCode => (VideoEditPhase$Idle).hashCode;

  @override
  String toString() => 'idle';
}

/// The user holds a handle.
final class VideoEditPhase$Dragging extends VideoEditPhase {
  /// Creates the phase.
  const VideoEditPhase$Dragging(this.handle);

  /// The held handle.
  final VideoHandle handle;

  @override
  bool operator ==(Object other) =>
      other is VideoEditPhase$Dragging && other.handle == handle;

  @override
  int get hashCode => Object.hash(VideoEditPhase$Dragging, handle);

  @override
  String toString() => 'dragging(${handle.name})';
}

/// The quality steps are open.
final class VideoEditPhase$ChoosingQuality extends VideoEditPhase {
  /// Creates the phase.
  const VideoEditPhase$ChoosingQuality({this.isWaiting = false});

  /// Whether the picture in the chosen quality is on its way: the video stands
  /// until it is there, and does not play by hand.
  final bool isWaiting;

  @override
  bool operator ==(Object other) =>
      other is VideoEditPhase$ChoosingQuality && other.isWaiting == isWaiting;

  @override
  int get hashCode => Object.hash(VideoEditPhase$ChoosingQuality, isWaiting);
}

/// The cover is being picked, with a `VideoCoverPicker`.
final class VideoEditPhase$PickingCover extends VideoEditPhase {
  /// Creates the phase.
  const VideoEditPhase$PickingCover();

  @override
  bool operator ==(Object other) => other is VideoEditPhase$PickingCover;

  @override
  int get hashCode => (VideoEditPhase$PickingCover).hashCode;

  @override
  String toString() => 'pickingCover';
}

/// What a press of the quality control does.
enum VideoQualityAccess {
  /// Opens the steps.
  open,

  /// Tells that the source is too small for a choice.
  lowSource,

  /// Nothing: a muted video has no choice of quality.
  muted,
}

/// The quality control.
@immutable
final class VideoQuality {
  /// Creates the value.
  const VideoQuality({
    required this.steps,
    required this.step,
    required this.access,
  });

  /// The steps offered, lowest first; never empty.
  final List<CompressionPreset> steps;

  /// The step the video goes at.
  final CompressionPreset step;

  /// What a press does.
  final VideoQualityAccess access;

  @override
  bool operator ==(Object other) =>
      other is VideoQuality &&
      listEquals(other.steps, steps) &&
      other.step == step &&
      other.access == access;

  @override
  int get hashCode => Object.hash(Object.hashAll(steps), step, access);

  @override
  String toString() =>
      'VideoQuality(${step.name} of ${steps.length}, ${access.name})';
}

/// A quality step as a control names it: `VideoEditController.stepChoices`.
@immutable
final class VideoStepChoice {
  /// Creates the choice.
  const VideoStepChoice({
    required this.step,
    required this.side,
    required this.isWhole,
  });

  /// The step.
  final CompressionPreset step;

  /// The shorter side of what it makes, as such a size is called: a video of
  /// 848 by 477 is one of 480.
  final int side;

  /// Whether it leaves the picture as large as it is after the crop.
  final bool isWhole;

  @override
  bool operator ==(Object other) =>
      other is VideoStepChoice &&
      other.step == step &&
      other.side == side &&
      other.isWhole == isWhole;

  @override
  int get hashCode => Object.hash(step, side, isWhole);

  @override
  String toString() =>
      'VideoStepChoice(${step.name}, $side${isWhole ? ', whole' : ''})';
}

/// Why the video cannot be finished now.
@immutable
sealed class VideoEditRefusal {
  const VideoEditRefusal();
}

/// A handle is held, or a cover is being picked. Nothing to tell the user: it
/// ends with the gesture.
final class VideoEditRefusal$Busy extends VideoEditRefusal {
  /// Creates the refusal.
  const VideoEditRefusal$Busy();

  @override
  bool operator ==(Object other) => other is VideoEditRefusal$Busy;

  @override
  int get hashCode => (VideoEditRefusal$Busy).hashCode;

  @override
  String toString() => 'busy';
}

/// The file would be larger than the host takes. To be told on the editor's
/// own surface.
final class VideoEditRefusal$TooLarge extends VideoEditRefusal {
  /// Creates the refusal.
  const VideoEditRefusal$TooLarge({
    required this.estimatedBytes,
    required this.limit,
  });

  /// About how many bytes the file would have.
  final int estimatedBytes;

  /// The most the host takes.
  final int limit;

  @override
  bool operator ==(Object other) =>
      other is VideoEditRefusal$TooLarge &&
      other.estimatedBytes == estimatedBytes &&
      other.limit == limit;

  @override
  int get hashCode =>
      Object.hash(VideoEditRefusal$TooLarge, estimatedBytes, limit);

  @override
  String toString() => 'tooLarge($estimatedBytes of $limit)';
}

/// Something the video tools tell once.
@immutable
sealed class VideoEditEvent {
  const VideoEditEvent();
}

/// A handle was let go or a command ended with another [part]: one step of a
/// history. A quality step is a setting beside the recipe and makes none.
final class VideoEditEvent$Step extends VideoEditEvent {
  /// Creates the event.
  const VideoEditEvent$Step(this.part);

  /// The new changes; null when there are none left.
  final VideoPart? part;

  @override
  bool operator ==(Object other) =>
      other is VideoEditEvent$Step && other.part == part;

  @override
  int get hashCode => Object.hash(VideoEditEvent$Step, part);

  @override
  String toString() => 'VideoEditEvent.step($part)';
}

/// The still of the cover or of an avatar could not be read. The choice
/// stands; only its picture is missing.
final class VideoEditEvent$StillFailed extends VideoEditEvent {
  /// Creates the event.
  const VideoEditEvent$StillFailed(this.code);

  /// The code of the `VideoFrameFailed`.
  final String code;

  @override
  bool operator ==(Object other) =>
      other is VideoEditEvent$StillFailed && other.code == code;

  @override
  int get hashCode => Object.hash(VideoEditEvent$StillFailed, code);

  @override
  String toString() => 'VideoEditEvent.stillFailed($code)';
}

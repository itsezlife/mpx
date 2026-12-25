import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_core/src/edit/video_part.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/video/video_effect_chain.dart';
import 'package:mpx_core/src/video/video_frame_reader.dart';

/// One video as an editor sees it: its moving picture and the few commands an
/// editor needs.
///
/// The editor never learns which player is behind it. Implemented over a
/// player by the package that has one; a host may bring its own. Whoever made
/// the surface releases it: an editor is given one and never does.
///
/// Playback always loops, inside [setLoop]'s range. Commands return at once
/// and their effect shows in [state]; one the video cannot take yet is kept
/// and applied when it can. Once the surface is released they do nothing.
///
/// `VideoSurfaceContract` (in `testing.dart`) holds every implementation to
/// this.
abstract interface class VideoSurface {
  /// Where the video stands. Starts as [VideoSurfaceState$Loading], and loads
  /// by itself.
  ValueListenable<VideoSurfaceState> get state;

  /// The playhead now, in the video's own time. Read it when painting: it
  /// moves on every frame and is never pushed.
  Duration get position;

  /// The time of the frame the moving picture stands still on; null while
  /// frames follow one another, before the first one, and where the surface
  /// cannot tell. One with [effects] always can.
  ///
  /// It is about the picture, not the commands: after [play] or [seekTo] it
  /// stays until the picture has another frame, and a paused video has it once
  /// its last frame is there. So a picture drawn over this one from
  /// [frames]' frame of the same time can cover it for as long as the value
  /// holds, and neither the time nor the colours jump when it comes and goes.
  /// [position] is not exact enough for that.
  ValueListenable<Duration?> get standingAt;

  /// The colour changes drawn into the moving picture, or null where the
  /// player has none.
  VideoEffectChain? get effects;

  /// Single frames of the same video.
  VideoFrameReader get frames;

  /// Plays, from the start of the loop when the playhead is outside it or at
  /// its end.
  void play();

  /// Stops at the frame shown.
  void pause();

  /// Moves the playhead to [position], clamped to the video. While paused it
  /// may leave the loop, to show the frame a trim handle is at; while playing
  /// it is clamped to the loop too.
  ///
  /// Call it with every move of a handle: the last place asked for is where
  /// the playhead ends. Those before it may be left out, and never come after
  /// it; while a finger moves, frames on the way keep showing as fast as the
  /// player has them. [play] goes on from the last place, whether its frame
  /// was shown or not.
  void seekTo(Duration position);

  /// Loops inside [range], clamped to the video, or over the whole video when
  /// null. A playhead the new range leaves outside jumps to its start while
  /// playing, and stays where it is while paused.
  void setLoop(VideoTrim? range);

  /// Turns the sound off or on.
  void setMuted({required bool muted});

  /// The moving picture, upright, filling the box it is given. The caller
  /// gives it a box of [VideoSurfaceState$Ready.size]'s shape. Until there is
  /// a frame it shows nothing.
  Widget buildPicture(BuildContext context);
}

/// Where a [VideoSurface] stands.
@immutable
sealed class VideoSurfaceState {
  const VideoSurfaceState();

  /// Being opened; [playing] is the wish to play once it can.
  const factory VideoSurfaceState.loading({bool playing}) =
      VideoSurfaceState$Loading;

  /// Open.
  const factory VideoSurfaceState.ready({
    required MediaDimensions size,
    required Duration duration,
    bool playing,
  }) = VideoSurfaceState$Ready;

  /// It cannot play.
  const factory VideoSurfaceState.failed(String code) =
      VideoSurfaceState$Failed;

  /// Whether it plays, or will as soon as it can.
  bool get playing;
}

/// See [VideoSurfaceState.loading].
final class VideoSurfaceState$Loading extends VideoSurfaceState {
  /// Creates the state.
  const VideoSurfaceState$Loading({this.playing = false});

  @override
  final bool playing;

  @override
  bool operator ==(Object other) =>
      other is VideoSurfaceState$Loading && other.playing == playing;

  @override
  int get hashCode => Object.hash(VideoSurfaceState$Loading, playing);

  @override
  String toString() => 'VideoSurfaceState.loading(playing: $playing)';
}

/// See [VideoSurfaceState.ready].
final class VideoSurfaceState$Ready extends VideoSurfaceState {
  /// Creates the state.
  const VideoSurfaceState$Ready({
    required this.size,
    required this.duration,
    this.playing = false,
  });

  /// The size of the picture as shown, upright.
  final MediaDimensions size;

  /// How long the video is.
  final Duration duration;

  @override
  final bool playing;

  @override
  bool operator ==(Object other) =>
      other is VideoSurfaceState$Ready &&
      other.size == size &&
      other.duration == duration &&
      other.playing == playing;

  @override
  int get hashCode => Object.hash(size, duration, playing);

  @override
  String toString() =>
      'VideoSurfaceState.ready(${size.width} x ${size.height}, $duration, '
      'playing: $playing)';
}

/// See [VideoSurfaceState.failed].
final class VideoSurfaceState$Failed extends VideoSurfaceState {
  /// Creates the state.
  const VideoSurfaceState$Failed(this.code);

  /// A short, stable reason free of user content.
  final String code;

  @override
  bool get playing => false;

  @override
  bool operator ==(Object other) =>
      other is VideoSurfaceState$Failed && other.code == code;

  @override
  int get hashCode => Object.hash(VideoSurfaceState$Failed, code);

  @override
  String toString() => 'VideoSurfaceState.failed($code)';
}

import 'package:flutter/foundation.dart';
import 'package:mpx_player/src/now_playing/now_playing_command.dart';
import 'package:mpx_player/src/now_playing/now_playing_details.dart';
import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/playback_queue.dart';

/// What the item of the system's controls does.
enum NowPlayingStatus {
  /// It sounds.
  playing,

  /// It is to play and does not sound yet. A system without such a state shows
  /// it as paused.
  loading,

  /// It stands.
  paused,
}

/// What has to stay awake for what plays.
enum NowPlayingWake {
  /// The app, out of its user's sight too.
  app,

  /// The screen.
  screen,
}

/// What a `NowPlayingSurface` shows.
@immutable
sealed class NowPlayingState {
  const NowPlayingState({this.wakes = const {}});

  /// Nothing.
  const factory NowPlayingState.hidden({Set<NowPlayingWake> wakes}) =
      NowPlayingState$Hidden;

  /// What has to stay awake, whether something is shown or not.
  final Set<NowPlayingWake> wakes;
}

/// The system's controls have nothing of this app.
final class NowPlayingState$Hidden extends NowPlayingState {
  /// Creates the state.
  const NowPlayingState$Hidden({super.wakes});

  @override
  bool operator ==(Object other) =>
      other is NowPlayingState$Hidden && setEquals(other.wakes, wakes);

  @override
  int get hashCode => Object.hashAllUnordered(wakes);

  @override
  String toString() => 'NowPlayingState.hidden($wakes)';
}

/// The system's controls show [item].
final class NowPlayingState$Shown extends NowPlayingState {
  /// Creates the state.
  const NowPlayingState$Shown({
    required this.item,
    required this.details,
    required this.status,
    this.controls = const {},
    this.position = Duration.zero,
    this.duration,
    this.speed = 1,
    this.speeds = const [],
    this.skipBy = Duration.zero,
    this.repeat = PlaybackRepeat.off,
    this.isShuffled = false,
    this.volume,
    super.wakes,
  });

  /// What it is.
  final PlaybackItem item;

  /// What to say about it.
  final NowPlayingDetails details;

  /// What it does.
  final NowPlayingStatus status;

  /// What its user can do. Everything else is off or not there.
  final Set<NowPlayingControl> controls;

  /// Where it was as the state came. From there it goes on by [rate]; it is not
  /// told again while it does.
  final Duration position;

  /// How long it is, or null while nobody knows.
  final Duration? duration;

  /// The speed chosen for it, which a paused one keeps.
  final double speed;

  /// The speeds [NowPlayingControl.speed] offers.
  final List<double> speeds;

  /// How far [NowPlayingControl.skip] goes where the system does not say.
  final Duration skipBy;

  /// What repeats.
  final PlaybackRepeat repeat;

  /// Whether the queue is shuffled.
  final bool isShuffled;

  /// The app's own volume, with [NowPlayingControl.volume] only.
  final double? volume;

  /// How fast [position] moves now: [speed] while it plays, else 0.
  double get rate => status == NowPlayingStatus.playing ? speed : 0;

  /// Whether [other] differs in nothing but [position].
  bool isSameBut(NowPlayingState other) =>
      other is NowPlayingState$Shown &&
      other.item == item &&
      other.details == details &&
      other.status == status &&
      setEquals(other.controls, controls) &&
      other.duration == duration &&
      other.speed == speed &&
      listEquals(other.speeds, speeds) &&
      other.skipBy == skipBy &&
      other.repeat == repeat &&
      other.isShuffled == isShuffled &&
      other.volume == volume &&
      setEquals(other.wakes, wakes);

  @override
  bool operator ==(Object other) =>
      other is NowPlayingState$Shown &&
      other.position == position &&
      isSameBut(other);

  @override
  int get hashCode => Object.hash(item, details, status, position, duration);

  @override
  String toString() =>
      'NowPlayingState.shown($item, $details, ${status.name}, $position of '
      '$duration, x$speed, ${repeat.name}, shuffled: $isShuffled, $volume, $controls, $wakes)';
}

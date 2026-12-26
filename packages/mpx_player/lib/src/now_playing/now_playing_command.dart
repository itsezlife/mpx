import 'package:flutter/foundation.dart';
import 'package:mpx_player/src/shared/playback_queue.dart';

/// What the system's controls may let their user do.
enum NowPlayingControl {
  /// Play, pause and toggle.
  playPause,

  /// End the item, by a button or by putting the entry away.
  stop,

  /// Go back in the queue.
  previous,

  /// Go on in the queue.
  next,

  /// Move the item to a position.
  seek,

  /// Move the item by an amount.
  skip,

  /// Choose what repeats.
  repeat,

  /// Shuffle the queue.
  shuffle,

  /// Choose the speed.
  speed,

  /// Set the app's own volume.
  volume,

  /// Open the app where the item is.
  open,
}

/// What the user asked for outside the app: a button of the system's controls,
/// a media key, a headset.
@immutable
sealed class NowPlayingCommand {
  const NowPlayingCommand();

  /// Play the item on.
  const factory NowPlayingCommand.play() = NowPlayingCommand$Play;

  /// Pause it; also what a surface says after the system paused it by itself.
  const factory NowPlayingCommand.pause() = NowPlayingCommand$Pause;

  /// Pause what plays, play what stands.
  const factory NowPlayingCommand.toggle() = NowPlayingCommand$Toggle;

  /// End the item.
  const factory NowPlayingCommand.stop() = NowPlayingCommand$Stop;

  /// Go back in the queue.
  const factory NowPlayingCommand.previous() = NowPlayingCommand$Previous;

  /// Go on in the queue.
  const factory NowPlayingCommand.next() = NowPlayingCommand$Next;

  /// Move the item to [position].
  const factory NowPlayingCommand.seekTo(Duration position) =
      NowPlayingCommand$SeekTo;

  /// Move the item by [amount], back when negative.
  const factory NowPlayingCommand.skip(Duration amount) =
      NowPlayingCommand$Skip;

  /// Repeat [repeat].
  const factory NowPlayingCommand.setRepeat(PlaybackRepeat repeat) =
      NowPlayingCommand$SetRepeat;

  /// Shuffle the queue, or put it back in the order it had before.
  const factory NowPlayingCommand.setShuffled({required bool shuffled}) =
      NowPlayingCommand$SetShuffled;

  /// Play at [speed].
  const factory NowPlayingCommand.setSpeed(double speed) =
      NowPlayingCommand$SetSpeed;

  /// Set the app's volume to [level].
  const factory NowPlayingCommand.setVolume(double level) =
      NowPlayingCommand$SetVolume;

  /// Open the app where the item is.
  const factory NowPlayingCommand.open() = NowPlayingCommand$Open;

  /// The control it belongs to.
  NowPlayingControl get control => switch (this) {
    NowPlayingCommand$Play() ||
    NowPlayingCommand$Pause() ||
    NowPlayingCommand$Toggle() => NowPlayingControl.playPause,
    NowPlayingCommand$Stop() => NowPlayingControl.stop,
    NowPlayingCommand$Previous() => NowPlayingControl.previous,
    NowPlayingCommand$Next() => NowPlayingControl.next,
    NowPlayingCommand$SeekTo() => NowPlayingControl.seek,
    NowPlayingCommand$Skip() => NowPlayingControl.skip,
    NowPlayingCommand$SetRepeat() => NowPlayingControl.repeat,
    NowPlayingCommand$SetShuffled() => NowPlayingControl.shuffle,
    NowPlayingCommand$SetSpeed() => NowPlayingControl.speed,
    NowPlayingCommand$SetVolume() => NowPlayingControl.volume,
    NowPlayingCommand$Open() => NowPlayingControl.open,
  };

  Object? get _value => switch (this) {
    NowPlayingCommand$SeekTo(:final position) => position,
    NowPlayingCommand$Skip(:final amount) => amount,
    NowPlayingCommand$SetRepeat(:final repeat) => repeat,
    NowPlayingCommand$SetShuffled(:final shuffled) => shuffled,
    NowPlayingCommand$SetSpeed(:final speed) => speed,
    NowPlayingCommand$SetVolume(:final level) => level,
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is NowPlayingCommand &&
      other.runtimeType == runtimeType &&
      other._value == _value;

  @override
  int get hashCode => Object.hash(runtimeType, _value);

  @override
  String toString() => 'NowPlayingCommand(${control.name}, $_value)';
}

/// See [NowPlayingCommand.play].
final class NowPlayingCommand$Play extends NowPlayingCommand {
  /// Creates the command.
  const NowPlayingCommand$Play();
}

/// See [NowPlayingCommand.pause].
final class NowPlayingCommand$Pause extends NowPlayingCommand {
  /// Creates the command.
  const NowPlayingCommand$Pause();
}

/// See [NowPlayingCommand.toggle].
final class NowPlayingCommand$Toggle extends NowPlayingCommand {
  /// Creates the command.
  const NowPlayingCommand$Toggle();
}

/// See [NowPlayingCommand.stop].
final class NowPlayingCommand$Stop extends NowPlayingCommand {
  /// Creates the command.
  const NowPlayingCommand$Stop();
}

/// See [NowPlayingCommand.previous].
final class NowPlayingCommand$Previous extends NowPlayingCommand {
  /// Creates the command.
  const NowPlayingCommand$Previous();
}

/// See [NowPlayingCommand.next].
final class NowPlayingCommand$Next extends NowPlayingCommand {
  /// Creates the command.
  const NowPlayingCommand$Next();
}

/// See [NowPlayingCommand.seekTo].
final class NowPlayingCommand$SeekTo extends NowPlayingCommand {
  /// Creates the command.
  const NowPlayingCommand$SeekTo(this.position);

  /// Where to.
  final Duration position;
}

/// See [NowPlayingCommand.skip].
final class NowPlayingCommand$Skip extends NowPlayingCommand {
  /// Creates the command.
  const NowPlayingCommand$Skip(this.amount);

  /// How far, back when negative.
  final Duration amount;
}

/// See [NowPlayingCommand.setRepeat].
final class NowPlayingCommand$SetRepeat extends NowPlayingCommand {
  /// Creates the command.
  const NowPlayingCommand$SetRepeat(this.repeat);

  /// What to repeat.
  final PlaybackRepeat repeat;
}

/// See [NowPlayingCommand.setShuffled].
final class NowPlayingCommand$SetShuffled extends NowPlayingCommand {
  /// Creates the command.
  const NowPlayingCommand$SetShuffled({required this.shuffled});

  /// Whether to.
  final bool shuffled;
}

/// See [NowPlayingCommand.setSpeed].
final class NowPlayingCommand$SetSpeed extends NowPlayingCommand {
  /// Creates the command.
  const NowPlayingCommand$SetSpeed(this.speed);

  /// How fast, 1 being as recorded.
  final double speed;
}

/// See [NowPlayingCommand.setVolume].
final class NowPlayingCommand$SetVolume extends NowPlayingCommand {
  /// Creates the command.
  const NowPlayingCommand$SetVolume(this.level);

  /// How loud, 1 being full.
  final double level;
}

/// See [NowPlayingCommand.open].
final class NowPlayingCommand$Open extends NowPlayingCommand {
  /// Creates the command.
  const NowPlayingCommand$Open();
}

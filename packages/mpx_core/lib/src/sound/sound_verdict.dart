import 'package:meta/meta.dart';

/// What the arbiter tells a claim to do.
@immutable
sealed class SoundVerdict {
  const SoundVerdict();

  /// Sound at full level. [playing] is false when a paused holder has its
  /// place back and stays paused until its user plays it. [fade] is how long
  /// the way back to the full level takes.
  const factory SoundVerdict.goOn({bool playing, Duration fade}) =
      SoundVerdict$GoOn;

  /// Sound at [level] (0 to 1) of the claim's own volume, reached over
  /// [fade].
  const factory SoundVerdict.goOnAtLevel(double level, {Duration fade}) =
      SoundVerdict$GoOnAtLevel;

  /// Pause and answer. [after] says what follows once the interrupter
  /// leaves.
  const factory SoundVerdict.pause({SoundAfter after}) = SoundVerdict$Pause;

  /// End and answer; a recording ends into its preview. The claim is over
  /// with the answer. The sound may still fade out over [fade] behind it.
  const factory SoundVerdict.stop({Duration fade}) = SoundVerdict$Stop;

  /// Do not sound yet; another verdict follows.
  const factory SoundVerdict.wait() = SoundVerdict$Wait;

  /// Do not sound; the claim is over.
  const factory SoundVerdict.refused(SoundRefusal reason) =
      SoundVerdict$Refused;
}

/// See [SoundVerdict.goOn].
final class SoundVerdict$GoOn extends SoundVerdict {
  /// Creates the verdict.
  const SoundVerdict$GoOn({this.playing = true, this.fade = Duration.zero});

  /// Whether the claim sounds, or only has its place back.
  final bool playing;

  /// How long the way back to the full level takes.
  final Duration fade;

  @override
  bool operator ==(Object other) =>
      other is SoundVerdict$GoOn &&
      other.playing == playing &&
      other.fade == fade;

  @override
  int get hashCode => Object.hash(SoundVerdict$GoOn, playing, fade);

  @override
  String toString() => 'SoundVerdict.goOn(playing: $playing, fade: $fade)';
}

/// See [SoundVerdict.goOnAtLevel].
final class SoundVerdict$GoOnAtLevel extends SoundVerdict {
  /// Creates the verdict.
  const SoundVerdict$GoOnAtLevel(this.level, {this.fade = Duration.zero});

  /// The share of the claim's own volume, 0 to 1.
  final double level;

  /// How long the way to [level] takes.
  final Duration fade;

  @override
  bool operator ==(Object other) =>
      other is SoundVerdict$GoOnAtLevel &&
      other.level == level &&
      other.fade == fade;

  @override
  int get hashCode => Object.hash(SoundVerdict$GoOnAtLevel, level, fade);

  @override
  String toString() => 'SoundVerdict.goOnAtLevel($level, fade: $fade)';
}

/// See [SoundVerdict.pause].
final class SoundVerdict$Pause extends SoundVerdict {
  /// Creates the verdict.
  const SoundVerdict$Pause({this.after = SoundAfter.nothing});

  /// What follows once the interrupter leaves.
  final SoundAfter after;

  @override
  bool operator ==(Object other) =>
      other is SoundVerdict$Pause && other.after == after;

  @override
  int get hashCode => Object.hash(SoundVerdict$Pause, after);

  @override
  String toString() => 'SoundVerdict.pause(after: ${after.name})';
}

/// See [SoundVerdict.stop].
final class SoundVerdict$Stop extends SoundVerdict {
  /// Creates the verdict.
  const SoundVerdict$Stop({this.fade = Duration.zero});

  /// How long the sound may still fade out.
  final Duration fade;

  @override
  bool operator ==(Object other) =>
      other is SoundVerdict$Stop && other.fade == fade;

  @override
  int get hashCode => Object.hash(SoundVerdict$Stop, fade);

  @override
  String toString() => 'SoundVerdict.stop(fade: $fade)';
}

/// See [SoundVerdict.wait].
final class SoundVerdict$Wait extends SoundVerdict {
  /// Creates the verdict.
  const SoundVerdict$Wait();

  @override
  bool operator ==(Object other) => other is SoundVerdict$Wait;

  @override
  int get hashCode => (SoundVerdict$Wait).hashCode;

  @override
  String toString() => 'SoundVerdict.wait()';
}

/// See [SoundVerdict.refused].
final class SoundVerdict$Refused extends SoundVerdict {
  /// Creates the verdict.
  const SoundVerdict$Refused(this.reason);

  /// Why.
  final SoundRefusal reason;

  @override
  bool operator ==(Object other) =>
      other is SoundVerdict$Refused && other.reason == reason;

  @override
  int get hashCode => Object.hash(SoundVerdict$Refused, reason);

  @override
  String toString() => 'SoundVerdict.refused(${reason.name})';
}

/// Why a claim was refused. The participant's caller shows it on its own
/// surface.
enum SoundRefusal {
  /// A call is on.
  callInProgress,

  /// The microphone records for another claim.
  microphoneTaken,

  /// The platform did not give the sound.
  activationFailed,
}

/// What a paused holder does once its interrupter leaves.
enum SoundAfter {
  /// It sounds again, unless it was silent before or its user paused it
  /// since.
  comesBackPlaying,

  /// It has its place back and stays paused.
  comesBackPaused,

  /// Nothing: it stays paused and has to file anew to sound.
  nothing,
}

/// A holder's answer.
enum SoundAnswer {
  /// The verdict is carried out. From a holder that may go on and had
  /// answered [silent]: it sounds again.
  done,

  /// The holder is silent of its own accord: it was not sounding when the
  /// verdict came, or its user paused it. It is not made to sound again by
  /// itself.
  silent,

  /// The holder may go on, and the platform does not let its player sound (a
  /// browser that waits for a touch). The claim is over: its verdict becomes
  /// [SoundVerdict.refused] with [SoundRefusal.activationFailed], and whoever
  /// it displaced has the sound back.
  refused,
}

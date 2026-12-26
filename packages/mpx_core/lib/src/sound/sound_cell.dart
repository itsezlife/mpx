import 'package:meta/meta.dart';
import 'package:mpx_core/src/sound/sound_inputs.dart';
import 'package:mpx_core/src/sound/sound_verdict.dart';

/// One cell of the arbitration table: what happens when something arrives
/// while a claim holds the sound.
@immutable
sealed class SoundCell {
  const SoundCell();

  /// Both sound.
  const factory SoundCell.beside() = SoundCell$Beside;

  /// The holder sounds at [level] while the arriving one does, reached over
  /// [down] and left over [up].
  const factory SoundCell.duck(double level, {Duration down, Duration up}) =
      SoundCell$Duck;

  /// The arriving one sounds at [level] while the holder does.
  const factory SoundCell.enterDucked(
    double level, {
    Duration down,
    Duration up,
  }) = SoundCell$EnterDucked;

  /// The holder pauses; [after] follows once the arriving one leaves.
  const factory SoundCell.pause([SoundAfter after]) = SoundCell$Pause;

  /// The holder ends.
  const factory SoundCell.stop({Duration fade}) = SoundCell$Stop;

  /// The arriving one waits until the holder leaves.
  const factory SoundCell.wait() = SoundCell$Wait;

  /// The arriving one is refused.
  const factory SoundCell.refuse(SoundRefusal reason) = SoundCell$Refuse;

  /// [on] or [off], by a switch of the host's.
  const factory SoundCell.when(
    SoundSwitch input, {
    required SoundCell on,
    required SoundCell off,
  }) = SoundCell$When;
}

/// See [SoundCell.beside].
final class SoundCell$Beside extends SoundCell {
  /// Creates the cell.
  const SoundCell$Beside();

  @override
  bool operator ==(Object other) => other is SoundCell$Beside;

  @override
  int get hashCode => (SoundCell$Beside).hashCode;

  @override
  String toString() => 'SoundCell.beside()';
}

/// See [SoundCell.duck].
final class SoundCell$Duck extends SoundCell {
  /// Creates the cell.
  const SoundCell$Duck(
    this.level, {
    this.down = Duration.zero,
    this.up = Duration.zero,
  });

  /// The share of the holder's own volume, 0 to 1.
  final double level;

  /// How long the way to [level] takes.
  final Duration down;

  /// How long the way back takes.
  final Duration up;

  @override
  bool operator ==(Object other) =>
      other is SoundCell$Duck &&
      other.level == level &&
      other.down == down &&
      other.up == up;

  @override
  int get hashCode => Object.hash(SoundCell$Duck, level, down, up);

  @override
  String toString() => 'SoundCell.duck($level, down: $down, up: $up)';
}

/// See [SoundCell.enterDucked].
final class SoundCell$EnterDucked extends SoundCell {
  /// Creates the cell.
  const SoundCell$EnterDucked(
    this.level, {
    this.down = Duration.zero,
    this.up = Duration.zero,
  });

  /// The share of the arriving claim's own volume, 0 to 1.
  final double level;

  /// How long the way to [level] takes.
  final Duration down;

  /// How long the way back takes.
  final Duration up;

  @override
  bool operator ==(Object other) =>
      other is SoundCell$EnterDucked &&
      other.level == level &&
      other.down == down &&
      other.up == up;

  @override
  int get hashCode => Object.hash(SoundCell$EnterDucked, level, down, up);

  @override
  String toString() => 'SoundCell.enterDucked($level, down: $down, up: $up)';
}

/// See [SoundCell.pause].
final class SoundCell$Pause extends SoundCell {
  /// Creates the cell.
  const SoundCell$Pause([this.after = SoundAfter.nothing]);

  /// What follows once the arriving one leaves.
  final SoundAfter after;

  @override
  bool operator ==(Object other) =>
      other is SoundCell$Pause && other.after == after;

  @override
  int get hashCode => Object.hash(SoundCell$Pause, after);

  @override
  String toString() => 'SoundCell.pause(${after.name})';
}

/// See [SoundCell.stop].
final class SoundCell$Stop extends SoundCell {
  /// Creates the cell.
  const SoundCell$Stop({this.fade = Duration.zero});

  /// How long the holder's sound may still fade out.
  final Duration fade;

  @override
  bool operator ==(Object other) =>
      other is SoundCell$Stop && other.fade == fade;

  @override
  int get hashCode => Object.hash(SoundCell$Stop, fade);

  @override
  String toString() => 'SoundCell.stop(fade: $fade)';
}

/// See [SoundCell.wait].
final class SoundCell$Wait extends SoundCell {
  /// Creates the cell.
  const SoundCell$Wait();

  @override
  bool operator ==(Object other) => other is SoundCell$Wait;

  @override
  int get hashCode => (SoundCell$Wait).hashCode;

  @override
  String toString() => 'SoundCell.wait()';
}

/// See [SoundCell.refuse].
final class SoundCell$Refuse extends SoundCell {
  /// Creates the cell.
  const SoundCell$Refuse(this.reason);

  /// Why.
  final SoundRefusal reason;

  @override
  bool operator ==(Object other) =>
      other is SoundCell$Refuse && other.reason == reason;

  @override
  int get hashCode => Object.hash(SoundCell$Refuse, reason);

  @override
  String toString() => 'SoundCell.refuse(${reason.name})';
}

/// See [SoundCell.when].
final class SoundCell$When extends SoundCell {
  /// Creates the cell.
  const SoundCell$When(this.input, {required this.on, required this.off});

  /// The switch that chooses.
  final SoundSwitch input;

  /// The cell while [input] is on.
  final SoundCell on;

  /// The cell while [input] is off.
  final SoundCell off;

  @override
  bool operator ==(Object other) =>
      other is SoundCell$When &&
      other.input == input &&
      other.on == on &&
      other.off == off;

  @override
  int get hashCode => Object.hash(SoundCell$When, input, on, off);

  @override
  String toString() => 'SoundCell.when(${input.name}, on: $on, off: $off)';
}

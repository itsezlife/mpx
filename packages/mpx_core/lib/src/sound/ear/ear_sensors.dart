import 'package:meta/meta.dart';

/// What the sensors of a phone tell of the ear: how far something is from the
/// earpiece, and how the phone moves.
///
/// It delivers readings and decides nothing: what they mean is
/// `RaisePolicy`'s, read by `PolicyRaiseDetector`.
///
/// ## Contract
///
/// - Nothing is read, and no battery is used, before [sense] asks for it.
/// - [sense] replaces what was asked before; asking for the same again is
///   harmless.
/// - Once [EarSense.near] is asked for, the distance of now is told without a
///   change of it.
/// - The times of all samples are of one clock.
/// - What the device does not have ([abilities]) is asked for in vain, never
///   an error.
/// - After [dispose] nothing is told and nothing is kept, the screen included.
///
/// `EarSensorsContract` (in `testing.dart`) holds every implementation to
/// this.
abstract interface class EarSensors {
  /// What this device has.
  Future<EarAbilities> get abilities;

  /// The readings, in the order they were made. A broadcast stream.
  Stream<EarSample> get samples;

  /// Reads what [sense] says from now on.
  void sense(EarSense sense);

  /// Reads nothing more. Idempotent.
  Future<void> dispose();
}

/// The sensors a device has.
@immutable
final class EarAbilities {
  /// Creates the abilities.
  const EarAbilities({required this.near, required this.motion});

  /// None of them.
  static const EarAbilities none = EarAbilities(near: false, motion: false);

  /// Whether it tells how near something is to the earpiece.
  final bool near;

  /// Whether it tells how it moves and which way is down.
  final bool motion;

  @override
  bool operator ==(Object other) =>
      other is EarAbilities && other.near == near && other.motion == motion;

  @override
  int get hashCode => Object.hash(near, motion);

  @override
  String toString() => 'EarAbilities(near: $near, motion: $motion)';
}

/// Which sensors are to be read now.
@immutable
final class EarSense {
  /// Creates the wish.
  const EarSense({
    this.near = false,
    this.motionEvery,
    this.turnsScreenOff = false,
  });

  /// Nothing, at no cost.
  static const EarSense nothing = EarSense();

  /// Whether the distance to the earpiece is read.
  final bool near;

  /// How often the motion is read; null for not at all.
  final Duration? motionEvery;

  /// Whether the screen goes dark, and takes no touch, while something is at
  /// the earpiece. Where the system does that by itself as soon as [near] is
  /// read, this changes nothing.
  final bool turnsScreenOff;

  @override
  bool operator ==(Object other) =>
      other is EarSense &&
      other.near == near &&
      other.motionEvery == motionEvery &&
      other.turnsScreenOff == turnsScreenOff;

  @override
  int get hashCode => Object.hash(near, motionEvery, turnsScreenOff);

  @override
  String toString() =>
      'EarSense(near: $near, motion: $motionEvery, '
      'screen off: $turnsScreenOff)';
}

/// One reading.
///
/// Accelerations are in metres per second squared, in the phone's own frame: x
/// to the right of the screen, y to its top, z out of it. One at rest reads
/// 9.8 upwards.
@immutable
sealed class EarSample {
  const EarSample(this.at);

  /// How far something is from the earpiece, out of the [maximum] the sensor
  /// can tell.
  const factory EarSample.distance(
    Duration at,
    double distance, {
    required double maximum,
  }) = EarSample$Distance;

  /// Which way is up: the part of the acceleration that is gravity's.
  const factory EarSample.gravity(Duration at, double x, double y, double z) =
      EarSample$Gravity;

  /// How the phone is moved: the acceleration without gravity's part.
  const factory EarSample.movement(Duration at, double x, double y, double z) =
      EarSample$Movement;

  /// Both in one, from a device that cannot tell them apart.
  const factory EarSample.acceleration(
    Duration at,
    double x,
    double y,
    double z,
  ) = EarSample$Acceleration;

  /// When it was read, on the clock of the sensors.
  final Duration at;
}

/// See [EarSample.distance].
final class EarSample$Distance extends EarSample {
  /// Creates the sample.
  const EarSample$Distance(super.at, this.distance, {required this.maximum});

  /// The distance, in centimetres where the sensor knows it.
  final double distance;

  /// The longest distance the sensor tells, which stands for "nothing there".
  final double maximum;
}

/// See [EarSample.gravity].
final class EarSample$Gravity extends EarSample {
  /// Creates the sample.
  const EarSample$Gravity(super.at, this.x, this.y, this.z);

  /// To the right of the screen.
  final double x;

  /// To the top of the screen.
  final double y;

  /// Out of the screen.
  final double z;
}

/// See [EarSample.movement].
final class EarSample$Movement extends EarSample {
  /// Creates the sample.
  const EarSample$Movement(super.at, this.x, this.y, this.z);

  /// To the right of the screen.
  final double x;

  /// To the top of the screen.
  final double y;

  /// Out of the screen.
  final double z;
}

/// See [EarSample.acceleration].
final class EarSample$Acceleration extends EarSample {
  /// Creates the sample.
  const EarSample$Acceleration(super.at, this.x, this.y, this.z);

  /// To the right of the screen.
  final double x;

  /// To the top of the screen.
  final double y;

  /// Out of the screen.
  final double z;
}

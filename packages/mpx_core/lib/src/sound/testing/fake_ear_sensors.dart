import 'dart:async';

import 'package:mpx_core/src/sound/ear/ear_sensors.dart';

/// [EarSensors] without a phone: they read what a test says, and only what was
/// asked for.
final class FakeEarSensors implements EarSensors {
  /// Creates sensors that have [has]; a phone lying on a table.
  FakeEarSensors({this.has = const EarAbilities(near: true, motion: true)});

  /// What the device has.
  final EarAbilities has;

  /// The farthest the sensor tells, in centimetres.
  static const double maximum = 8;

  /// Every wish that differed from the one before, oldest first.
  final List<EarSense> asked = [];

  /// What is read now.
  EarSense sensed = EarSense.nothing;

  /// Whether the screen is dark because something is near.
  bool get isScreenOff => sensed.turnsScreenOff && has.near && distance < 5;

  /// Whether [dispose] ran.
  bool isDisposed = false;

  /// The time of the next reading.
  Duration now = const Duration(minutes: 1);

  /// How far something is.
  double distance = maximum;

  final StreamController<EarSample> _samples = StreamController.broadcast(
    sync: true,
  );

  @override
  Future<EarAbilities> get abilities async => has;

  @override
  Stream<EarSample> get samples => _samples.stream;

  @override
  void sense(EarSense sense) {
    if (isDisposed || sense == sensed) return;
    final tells = sense.near && !sensed.near;
    asked.add(sense);
    sensed = sense;
    if (tells) scheduleMicrotask(_tellDistance);
  }

  void _tellDistance() {
    if (!sensed.near || !has.near) return;
    _tell(EarSample.distance(now, distance, maximum: maximum));
  }

  /// Brings something near the earpiece, or takes it away.
  void setNear({required bool near}) {
    distance = near ? 0 : maximum;
    pass(const Duration(milliseconds: 15));
    _tellDistance();
  }

  /// Holds the phone so that gravity points this way.
  void hold(double x, double y, double z) {
    pass(const Duration(milliseconds: 15));
    if (sensed.motionEvery == null || !has.motion) return;
    _tell(EarSample.gravity(now, x, y, z));
  }

  /// Pushes the phone this way.
  void push(double x, double y, double z) {
    pass(const Duration(milliseconds: 15));
    if (sensed.motionEvery == null || !has.motion) return;
    _tell(EarSample.movement(now, x, y, z));
  }

  /// Holds the phone as at the ear, which counts as raised.
  void holdUpright() => hold(2.5, 9, 1);

  /// Lays it down.
  void layDown() => hold(0, 0, 9.8);

  /// Lets time pass until the next reading.
  void pass(Duration time) => now += time;

  void _tell(EarSample sample) {
    if (!isDisposed) _samples.add(sample);
  }

  @override
  Future<void> dispose() async {
    if (isDisposed) return;
    isDisposed = true;
    sensed = EarSense.nothing;
    await _samples.close();
  }
}

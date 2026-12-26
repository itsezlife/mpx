import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/sound/ear/ear_sensors.dart';

/// What an [EarSensors] contract run needs besides the sensors.
final class EarSensorsHarness {
  /// Creates a harness around [sensors], of a device that has all of them.
  const EarSensorsHarness({
    required this.sensors,
    required this.setNear,
    required this.move,
    required this.isReading,
    required this.isScreenOff,
    this.dispose,
  });

  /// The sensors under test.
  final EarSensors sensors;

  /// Brings something near the earpiece, or takes it away.
  final FutureOr<void> Function({required bool near}) setNear;

  /// Makes the device tell of its motion once, if it is asked to.
  final FutureOr<void> Function() move;

  /// Whether the device reads any sensor.
  final bool Function() isReading;

  /// Whether the device darkens its screen when something is near.
  final bool Function() isScreenOff;

  /// Releases what the harness made besides [sensors].
  final FutureOr<void> Function()? dispose;
}

/// The contract every [EarSensors] meets; see its documentation.
abstract final class EarSensorsContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<EarSensorsHarness> Function() create) {
    group('EarSensors contract', () {
      late EarSensorsHarness harness;
      late List<EarSample> read;
      late StreamSubscription<EarSample> subscription;

      const near = EarSense(near: true);
      const motion = EarSense(motionEvery: Duration(milliseconds: 30));
      const all = EarSense(
        near: true,
        motionEvery: Duration(milliseconds: 30),
        turnsScreenOff: true,
      );

      setUp(() async {
        harness = await create();
        read = [];
        subscription = harness.sensors.samples.listen(read.add);
        expect(
          await harness.sensors.abilities,
          const EarAbilities(near: true, motion: true),
        );
      });
      tearDown(() async {
        await subscription.cancel();
        await harness.sensors.dispose();
        await harness.dispose?.call();
      });

      Future<void> sense(EarSense sense) async {
        harness.sensors.sense(sense);
        await pumpEventQueue();
      }

      Future<void> act() async {
        await harness.setNear(near: true);
        await harness.move();
        await harness.setNear(near: false);
        await pumpEventQueue();
      }

      List<bool> distances() => [
        for (final sample in read)
          if (sample case EarSample$Distance(:final distance, :final maximum))
            distance < 5 && distance != maximum,
      ];

      test('reads nothing before it is asked', () async {
        await act();
        expect(harness.isReading(), isFalse);
        expect(read, isEmpty);
      });

      test('tells the distance of now, then each change', () async {
        await sense(near);
        expect(distances(), [false]);
        await harness.setNear(near: true);
        await harness.setNear(near: false);
        await pumpEventQueue();
        expect(distances(), [false, true, false]);
      });

      test('asked for the same again, it goes on as it was', () async {
        await sense(near);
        await sense(near);
        expect(distances(), [false]);
      });

      test('tells which way is up and how it moves', () async {
        await sense(motion);
        await harness.move();
        await pumpEventQueue();
        expect(read.whereType<EarSample$Distance>(), isEmpty);
        final gravity = read.whereType<EarSample$Gravity>();
        if (gravity.isEmpty) {
          expect(read.whereType<EarSample$Acceleration>(), isNotEmpty);
        } else {
          expect(read.whereType<EarSample$Movement>(), isNotEmpty);
        }
      });

      test('its times only go on', () async {
        await sense(all);
        await act();
        await act();
        final times = [for (final sample in read) sample.at];
        expect(times, [...times]..sort());
      });

      test('stops what is no longer asked for', () async {
        await sense(all);
        await sense(EarSense.nothing);
        read.clear();
        await act();
        expect(read, isEmpty);
        expect(harness.isReading(), isFalse);
      });

      test('darkens the screen only while it is asked to', () async {
        await sense(near);
        expect(harness.isScreenOff(), isFalse);
        await sense(all);
        expect(harness.isScreenOff(), isTrue);
        await sense(near);
        expect(harness.isScreenOff(), isFalse);
      });

      test('disposed, it keeps nothing and tells nothing', () async {
        await sense(all);
        await harness.sensors.dispose();
        await harness.sensors.dispose();
        read.clear();
        await act();
        harness.sensors.sense(all);
        await act();
        expect(read, isEmpty);
        expect(harness.isReading(), isFalse);
        expect(harness.isScreenOff(), isFalse);
      });
    });
  }
}

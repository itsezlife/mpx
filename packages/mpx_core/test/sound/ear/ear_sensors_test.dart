import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

import 'fake_native_ear.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FakeEarSensors', () {
    EarSensorsContract.run(() {
      final sensors = FakeEarSensors();
      return EarSensorsHarness(
        sensors: sensors,
        setNear: sensors.setNear,
        move: () => sensors
          ..layDown()
          ..push(0, 0, 1),
        isReading: () =>
            sensors.sensed.near || sensors.sensed.motionEvery != null,
        isScreenOff: () => sensors.sensed.turnsScreenOff,
      );
    });
  });

  group('PlatformEarSensors', () {
    EarSensorsContract.run(() {
      final native = FakeNativeEar();
      return EarSensorsHarness(
        sensors: PlatformEarSensors(channel: native.channel),
        setNear: native.setNear,
        move: native.move,
        isReading: () => native.isReading,
        isScreenOff: () => native.isScreenOff,
        dispose: native.close,
      );
    });

    test('asks for the motion in microseconds', () async {
      final native = FakeNativeEar();
      addTearDown(native.close);
      final sensors = PlatformEarSensors(channel: native.channel);
      addTearDown(sensors.dispose);
      await sensors.abilities;
      sensors.sense(const EarSense(motionEvery: Duration(milliseconds: 30)));
      await pumpEventQueue();
      expect(native.motionEvery, 30000);
    });

    test('a screen the system does not darken is reported, and the phone is '
        'read all the same', () async {
      final events = RecordingDiagnostics.install();
      final native = FakeNativeEar()
        ..refusal = PlatformException(code: 'refused', message: 'WAKE_LOCK');
      addTearDown(native.close);
      final sensors = PlatformEarSensors(channel: native.channel);
      addTearDown(sensors.dispose);
      final read = <EarSample>[];
      sensors.samples.listen(read.add);
      await sensors.abilities;
      sensors.sense(const EarSense(near: true, turnsScreenOff: true));
      await pumpEventQueue();
      expect(events.events, [
        isMpxEvent(
          level: MpxEventLevel.warning,
          op: SoundOp.handFailed,
          fields: {'step': 'ear.sense'},
          error: isA<PlatformException>(),
        ),
      ]);
      expect(read, isNotEmpty);
    });

    test('has nothing where no native side answers', () async {
      final sensors = PlatformEarSensors();
      addTearDown(sensors.dispose);
      expect(await sensors.abilities, EarAbilities.none);
    });

    test('the one opened last hears', () async {
      final native = FakeNativeEar();
      addTearDown(native.close);
      final before = PlatformEarSensors(channel: native.channel);
      final read = <EarSample>[];
      before.samples.listen(read.add);
      before.sense(const EarSense(near: true));
      await pumpEventQueue();
      expect(read, hasLength(1));
      final after = PlatformEarSensors(channel: native.channel);
      addTearDown(after.dispose);
      await before.dispose();
      after.sense(const EarSense(near: true));
      await pumpEventQueue();
      expect(native.readsNear, isTrue);
      expect(read, hasLength(1));
    });
  });
}

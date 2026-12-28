import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

const _minute = Duration(minutes: 1);

/// A phone in front of its user.
final class _Rig {
  _Rig(this.policy, {EarAbilities? has})
    : sensors = has == null ? FakeEarSensors() : FakeEarSensors(has: has) {
    detector = PolicyRaiseDetector(
      sensors: sensors,
      policy: policy,
      clock: () => clock,
    )..addEarListener(() => told.add(detector.isAtEar ? 'ear' : 'away'));
  }

  final RaisePolicy policy;
  final FakeEarSensors sensors;
  late final PolicyRaiseDetector detector;
  Duration clock = _minute;
  bool mayStart = true;

  /// What was told, in order.
  final List<String> told = [];

  late final RaiseSurface surface = RaiseSurface(
    mayStart: () => mayStart,
    onRaised: (after) =>
        told.add('raised, record after ${after.inMilliseconds}'),
    onLowered: () => told.add('lowered'),
  );

  Future<void> begin(RaiseUse use, {bool inFront = true}) async {
    // The device tells what it has first.
    await pumpEventQueue();
    if (inFront) detector.enter(surface);
    detector.use(use);
    await pumpEventQueue();
  }

  Future<void> raise() async {
    sensors.holdUpright();
    await pumpEventQueue();
    sensors.setNear(near: true);
  }

  void lower() {
    sensors
      ..setNear(near: false)
      ..layDown();
  }
}

void main() {
  const platforms = {'Android': RaisePolicy.android, 'iOS': RaisePolicy.ios};
  const noMotion = EarAbilities(near: true, motion: false);

  // State × trigger × platform. The state is what the ear is for and whether a
  // surface is in front; the trigger what the phone does.
  group('raise table:', () {
    final rows =
        <
          (
            String id,
            String name,
            RaiseUse use,
            Future<void> Function(_Rig rig) trigger, {
            List<String> android,
            List<String> ios,
            bool inFront,
            bool mayStart,
            EarAbilities? has,
          })
        >[
          (
            'R-63 (V-20)',
            'at rest, raised',
            RaiseUse.start,
            (rig) => rig.raise(),
            android: ['ear', 'raised, record after 0'],
            ios: ['ear', 'raised, record after 0'],
            inFront: true,
            mayStart: true,
            has: null,
          ),
          (
            'P-36 (V-20)',
            'at rest, something near a phone that lies',
            RaiseUse.start,
            (rig) async => rig.sensors
              ..layDown()
              ..setNear(near: true)
              ..layDown(),
            android: [],
            ios: [],
            inFront: true,
            mayStart: true,
            has: null,
          ),
          (
            'P-36 (V-20)',
            'at rest, raised and not near',
            RaiseUse.start,
            (rig) async => rig.sensors
              ..holdUpright()
              ..holdUpright(),
            android: [],
            ios: [],
            inFront: true,
            mayStart: true,
            has: null,
          ),
          (
            'R-64 (V-20)',
            'at rest, raised while the surface may not start',
            RaiseUse.start,
            (rig) => rig.raise(),
            android: [],
            ios: [],
            inFront: true,
            mayStart: false,
            has: null,
          ),
          (
            'R-64 (V-20)',
            'at rest, raised with no surface in front',
            RaiseUse.start,
            (rig) => rig.raise(),
            android: [],
            ios: [],
            inFront: false,
            mayStart: true,
            has: null,
          ),
          (
            'R-64 (V-20)',
            'something else holds the sound, raised',
            RaiseUse.none,
            (rig) => rig.raise(),
            android: [],
            ios: [],
            inFront: true,
            mayStart: true,
            has: null,
          ),
          (
            'P-36 (V-20)',
            'at rest, near, on a phone that tells no motion',
            RaiseUse.start,
            (rig) async => rig.sensors.setNear(near: true),
            android: [],
            ios: [],
            inFront: true,
            mayStart: true,
            has: noMotion,
          ),
          (
            'R-65 (V-20)',
            'at rest, raised and lowered',
            RaiseUse.start,
            (rig) async {
              await rig.raise();
              rig.lower();
            },
            android: ['ear', 'raised, record after 0', 'away', 'lowered'],
            ios: ['ear', 'raised, record after 0', 'away', 'lowered'],
            inFront: true,
            mayStart: true,
            has: null,
          ),
          (
            'P-37 (V-20)',
            'listening, raised',
            RaiseUse.listen,
            (rig) => rig.raise(),
            android: ['ear'],
            ios: ['ear'],
            inFront: true,
            mayStart: true,
            has: null,
          ),
          (
            'P-36 (V-20)',
            'listening, near and not raised',
            RaiseUse.listen,
            (rig) async => rig.sensors
              ..layDown()
              ..setNear(near: true),
            android: [],
            ios: ['ear'],
            inFront: true,
            mayStart: true,
            has: null,
          ),
          (
            'P-36 (V-20)',
            'listening, near, on a phone that tells no motion',
            RaiseUse.listen,
            (rig) async => rig.sensors.setNear(near: true),
            android: ['ear'],
            ios: ['ear'],
            inFront: true,
            mayStart: true,
            has: noMotion,
          ),
          (
            'P-37 (V-20)',
            'listening, raised with no surface in front',
            RaiseUse.listen,
            (rig) => rig.raise(),
            android: [],
            ios: ['ear'],
            inFront: false,
            mayStart: true,
            has: null,
          ),
          (
            'P-37 (V-20)',
            'listening, raised while the surface may not start',
            RaiseUse.listen,
            (rig) => rig.raise(),
            android: ['ear'],
            ios: ['ear'],
            inFront: true,
            mayStart: false,
            has: null,
          ),
          (
            'P-38 (V-20)',
            'listening at the ear, lowered',
            RaiseUse.listen,
            (rig) async {
              await rig.raise();
              rig.lower();
            },
            android: ['ear', 'away'],
            ios: ['ear', 'away'],
            inFront: true,
            mayStart: true,
            has: null,
          ),
          (
            'P-38 (V-20)',
            'listening at the ear, tilted there',
            RaiseUse.listen,
            (rig) async {
              await rig.raise();
              rig.sensors
                ..pass(const Duration(seconds: 3))
                ..layDown();
            },
            android: ['ear'],
            ios: ['ear'],
            inFront: true,
            mayStart: true,
            has: null,
          ),
          (
            'R-66 (V-20)',
            'the message ends at the ear',
            RaiseUse.listen,
            (rig) async {
              await rig.raise();
              rig
                ..clock += const Duration(seconds: 4)
                ..detector.use(RaiseUse.start);
            },
            android: ['ear', 'raised, record after 0'],
            ios: ['ear', 'raised, record after 1000'],
            inFront: true,
            mayStart: true,
            has: null,
          ),
          (
            'R-66 (V-20)',
            'the message ends at the ear and a raise starts nothing',
            RaiseUse.listen,
            (rig) async {
              await rig.raise();
              rig
                ..clock += const Duration(seconds: 4)
                ..detector.use(RaiseUse.none);
            },
            android: ['ear', 'away'],
            ios: ['ear', 'away'],
            inFront: true,
            mayStart: true,
            has: null,
          ),
          (
            'P-39 (V-20)',
            'a headset or a call comes while listening at the ear',
            RaiseUse.listen,
            (rig) async {
              await rig.raise();
              rig.detector.use(RaiseUse.none);
            },
            android: ['ear', 'away'],
            ios: ['ear', 'away'],
            inFront: true,
            mayStart: true,
            has: null,
          ),
          (
            'R-65 (V-20)',
            'recording at the ear, lowered',
            RaiseUse.start,
            (rig) async {
              await rig.raise();
              rig
                ..mayStart = false
                ..detector.use(RaiseUse.record);
              rig.lower();
            },
            android: ['ear', 'raised, record after 0', 'away', 'lowered'],
            ios: ['ear', 'raised, record after 0', 'away', 'lowered'],
            inFront: true,
            mayStart: true,
            has: null,
          ),
        ];
    for (final row in rows) {
      for (final MapEntry(key: platform, value: policy) in platforms.entries) {
        test('${row.$1} ${row.$2}: $platform', () async {
          final rig = _Rig(policy, has: row.has)..mayStart = row.mayStart;
          await rig.begin(row.$3, inFront: row.inFront);
          await row.$4(rig);
          await pumpEventQueue();
          expect(rig.told, platform == 'iOS' ? row.ios : row.android);
        });
      }
    }
  });

  group('P-36 (V-20) what is read:', () {
    const motion = Duration(milliseconds: 30);

    test('nothing until something can come of it, and nothing after', () async {
      for (final policy in platforms.values) {
        final rig = _Rig(policy);
        await rig.begin(RaiseUse.start, inFront: false);
        expect(rig.sensors.sensed, EarSense.nothing);
        rig.detector.enter(rig.surface);
        expect(rig.sensors.sensed.motionEvery, motion);
        rig.detector.leave(rig.surface);
        expect(rig.sensors.sensed, EarSense.nothing);
        rig.detector
          ..enter(rig.surface)
          ..use(RaiseUse.none);
        expect(rig.sensors.sensed, EarSense.nothing);
      }
    });

    test('Android reads the distance all along', () async {
      final rig = _Rig(RaisePolicy.android);
      await rig.begin(RaiseUse.start);
      expect(
        rig.sensors.sensed,
        const EarSense(near: true, motionEvery: motion),
      );
      await rig.begin(RaiseUse.listen);
      expect(
        rig.sensors.sensed,
        const EarSense(near: true, motionEvery: motion),
      );
    });

    test(
      'iOS reads it for a second after a raise, and with what plays',
      () async {
        final rig = _Rig(RaisePolicy.ios);
        await rig.begin(RaiseUse.start);
        expect(rig.sensors.sensed, const EarSense(motionEvery: motion));
        rig.sensors
          ..holdUpright()
          ..layDown();
        expect(
          rig.sensors.sensed,
          const EarSense(near: true, motionEvery: motion),
        );
        rig.sensors
          ..pass(const Duration(milliseconds: 1001))
          ..layDown();
        expect(rig.sensors.sensed, const EarSense(motionEvery: motion));
        rig.detector.use(RaiseUse.listen);
        expect(rig.sensors.sensed, const EarSense(near: true));
      },
    );

    test(
      'nothing with the policy off, or on a device without an ear',
      () async {
        for (final rig in [
          _Rig(RaisePolicy.of(SoundPlatform.desktop)),
          _Rig(RaisePolicy.of(SoundPlatform.web)),
          _Rig(RaisePolicy.android, has: EarAbilities.none),
          _Rig(
            RaisePolicy.ios,
            has: const EarAbilities(near: false, motion: true),
          ),
        ]) {
          await rig.begin(RaiseUse.start);
          rig.detector.use(RaiseUse.listen);
          expect(rig.sensors.asked, isEmpty);
        }
      },
    );
  });

  group('P-40 (V-20) the screen:', () {
    test('Android: dark at the ear, from a raise until it is over', () async {
      final rig = _Rig(RaisePolicy.android);
      await rig.begin(RaiseUse.listen);
      rig.sensors.setNear(near: true);
      expect(rig.sensors.isScreenOff, isFalse);
      rig.sensors.setNear(near: false);
      await rig.raise();
      expect(rig.sensors.isScreenOff, isTrue);
      rig.sensors
        ..pass(const Duration(seconds: 5))
        ..layDown();
      expect(rig.sensors.isScreenOff, isTrue, reason: 'still at the ear');
      rig.lower();
      rig.sensors
        ..pass(const Duration(seconds: 5))
        ..layDown();
      expect(rig.sensors.sensed.turnsScreenOff, isFalse);
    });

    final ways = <String, void Function(_Rig rig)>{
      'what plays ends': (rig) => rig.detector.use(RaiseUse.none),
      'the surface is left': (rig) => rig.detector.leave(rig.surface),
      'it is disposed': (rig) => rig.detector.dispose(),
    };
    ways.forEach((name, way) {
      test('it is given back when $name', () async {
        final rig = _Rig(RaisePolicy.android);
        await rig.begin(RaiseUse.listen);
        await rig.raise();
        expect(rig.sensors.isScreenOff, isTrue);
        way(rig);
        expect(rig.sensors.sensed, EarSense.nothing);
      });
    });

    test('a phone that tells no motion: only once at the ear', () async {
      final rig = _Rig(RaisePolicy.android, has: noMotion);
      await rig.begin(RaiseUse.listen);
      expect(rig.sensors.sensed, const EarSense(near: true));
      rig.sensors.setNear(near: true);
      expect(rig.sensors.isScreenOff, isTrue);
    });

    test('a host can leave it on', () async {
      final rig = _Rig(RaisePolicy.android.copyWith(turnsScreenOff: false));
      await rig.begin(RaiseUse.listen);
      await rig.raise();
      expect(rig.told, ['ear']);
      expect(rig.sensors.isScreenOff, isFalse);
    });
  });

  group('B-21 (V-20) a sensor that is stuck:', () {
    test('Android believes it once it changed', () async {
      final rig = _Rig(RaisePolicy.android);
      rig.sensors.distance = 0;
      await rig.begin(RaiseUse.listen);
      rig.sensors
        ..holdUpright()
        ..setNear(near: true);
      expect(rig.told, isEmpty);
      rig.sensors
        ..setNear(near: false)
        ..setNear(near: true);
      expect(rig.told, ['ear']);
    });
  });

  test('what is heard at the ear stays there when its surface goes, and '
      'leaves it when another is seen', () async {
    final rig = _Rig(RaisePolicy.android);
    await rig.begin(RaiseUse.listen);
    await rig.raise();
    rig.detector.leave(rig.surface);
    expect(rig.told, ['ear']);
    rig.sensors.distance = FakeEarSensors.maximum;
    rig.detector.enter(rig.surface);
    await pumpEventQueue();
    expect(rig.told, ['ear', 'away']);
  });

  test('R-66 what fails at once at the ear is not started again and '
      'again', () async {
    final rig = _Rig(RaisePolicy.android);
    await rig.begin(RaiseUse.start);
    await rig.raise();
    for (final use in [RaiseUse.listen, RaiseUse.record]) {
      rig.detector.use(use);
      rig.clock += const Duration(milliseconds: 100);
      rig.detector.use(RaiseUse.start);
    }
    rig.sensors.layDown();
    expect(rig.told, ['ear', 'raised, record after 0']);
  });
}

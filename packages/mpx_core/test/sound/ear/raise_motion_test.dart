import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

/// Readings of a phone lying flat, so that a push is 9.8 times its movement
/// out of the screen, every 15 ms.
final class _Phone {
  _Phone(RaiseMotionRule rule) : motion = RaiseMotion(rule) {
    motion.read(EarSample.gravity(at, 0, 0, 9.8), isNear: false);
  }

  final RaiseMotion motion;
  Duration at = const Duration(seconds: 5);

  bool get isRaised => motion.isRaised(at);

  void push(double strength, int times, {bool isNear = false}) {
    for (var i = 0; i < times; i++) {
      at += const Duration(milliseconds: 15);
      motion
        ..read(EarSample.movement(at, 0, 0, strength / 9.8), isNear: isNear)
        ..expire(at);
    }
  }

  void hold(double x, double y, double z) {
    at += const Duration(milliseconds: 15);
    motion.read(EarSample.gravity(at, x, y, z), isNear: false);
  }

  void wait(int milliseconds) => at += Duration(milliseconds: milliseconds);
}

void main() {
  const android = RaiseMotionRule();
  final ios = RaisePolicy.ios.motion;

  group('P-36 (V-20) a push one way and back:', () {
    // The first reading of each way only turns the sign round, as the reading
    // before it has to point the same way.
    final rows = <(String, List<(double, int)>, bool)>[
      ('six up, six down', [(20, 7), (-20, 7)], true),
      ('six down, six up', [(-20, 7), (20, 7)], true),
      ('five up are too few', [(20, 6), (-20, 9)], false),
      ('five down are too few', [(20, 7), (-20, 6)], false),
      ('weak ones do not count', [(14.9, 9), (-14.9, 9)], false),
      ('one way only', [(20, 30)], false),
      ('nine weak between are forgiven', [(20, 7), (5, 9), (-20, 7)], true),
      ('ten weak start it over', [(20, 7), (5, 10), (-20, 7)], false),
    ];
    for (final (name, pushes, raised) in rows) {
      test(name, () {
        final phone = _Phone(android);
        for (final (strength, times) in pushes) {
          phone.push(strength, times);
        }
        expect(phone.isRaised, raised);
      });
    }

    test('none begins while something is near', () {
      final phone = _Phone(android)
        ..push(20, 7, isNear: true)
        ..push(-20, 7, isNear: true);
      expect(phone.isRaised, isFalse);
    });

    test('one that was used is over', () {
      final phone = _Phone(android)
        ..push(20, 7)
        ..push(-20, 7);
      expect(phone.isRaised, isTrue);
      phone.motion.use();
      phone.wait(61);
      expect(phone.isRaised, isFalse);
    });
  });

  group('P-36 (V-20) how long it waits for the ear:', () {
    test('Android: a second, and 60 ms after its last reading', () {
      final phone = _Phone(android)
        ..push(20, 7)
        ..push(-20, 7)
        ..wait(985)
        ..push(0, 1);
      expect(phone.isRaised, isTrue);
      phone.push(0, 1);
      expect(phone.isRaised, isTrue);
      phone.wait(61);
      expect(phone.isRaised, isFalse);
    });

    test('iOS: a second after it was made', () {
      final phone = _Phone(ios)
        ..push(20, 7)
        ..push(-20, 7)
        ..push(0, 1)
        ..wait(900);
      expect(phone.isRaised, isTrue);
      phone.wait(200);
      expect(phone.isRaised, isFalse);
    });
  });

  group('P-36 (V-20) held as at the ear:', () {
    for (final (name, x, y, z, raised) in [
      ('upright and tilted', 2.0, 9.0, 1.0, true),
      ('tilted the other way', -2.0, 9.0, -1.0, true),
      ('upright, not tilted', 1.0, 9.6, 1.0, false),
      ('facing up', 2.0, 5.0, 8.0, false),
      ('upside down', 2.0, -9.0, 1.0, false),
    ]) {
      test(name, () {
        final phone = _Phone(android)..hold(x, y, z);
        expect(phone.isRaised, raised);
      });
    }

    test('it counts for 60 ms after', () {
      final phone = _Phone(android)
        ..hold(2, 9, 1)
        ..hold(0, 0, 9.8);
      expect(phone.isRaised, isTrue);
      phone.wait(50);
      expect(phone.isRaised, isFalse);
    });

    test('a host can leave it out', () {
      final phone = _Phone(android.copyWith(countsUpright: false))
        ..hold(2, 9, 1);
      expect(phone.isRaised, isFalse);
    });
  });

  test('P-36 (V-20) a phone with one sensor for both tells it as well', () {
    final motion = RaiseMotion(android);
    var at = const Duration(seconds: 1);
    void read(double x, double y, double z) {
      at += const Duration(milliseconds: 30);
      motion.read(EarSample.acceleration(at, x, y, z), isNear: false);
    }

    // The first reading settles nothing: gravity is learned slowly.
    for (var i = 0; i < 400; i++) {
      read(0, 0, 9.8);
    }
    expect(motion.isRaised(at), isFalse);
    for (var i = 0; i < 400; i++) {
      read(2.5, 9, 1);
    }
    expect(motion.isRaised(at), isTrue);
  });
}

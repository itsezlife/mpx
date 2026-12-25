import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/src/camera/camera_tilt.dart';

// Up in the device's axes (x to its right side, y to its top edge, z out of
// the screen), in m/s2, for a device turned so many degrees clockwise.
const _upright = (0.0, 9.81, 0.0);
const _cw10 = (-1.7035, 9.6610, 0.0);
const _ccw10 = (1.7035, 9.6610, 0.0);
const _cw90 = (-9.81, 0.0, 0.0);
const _cw100 = (-9.6610, -1.7035, 0.0);
const _cw170 = (-1.7035, -9.6610, 0.0);
const _cw190 = (1.7035, -9.6610, 0.0);
const _cw260 = (9.6610, -1.7035, 0.0);
const _cw280 = (9.6610, 1.7035, 0.0);

void main() {
  test('a photo is levelled by the turn its device was held past the '
      'quarter it was saved in, clockwise', () {
    final table = <(String, (double, double, double), int, double?)>[
      ('held upright', _upright, 0, null),
      ('clockwise', _cw10, 0, 10),
      ('counter-clockwise', _ccw10, 0, -10),
      ('on its right side, level', _cw90, 1, null),
      ('past its right side', _cw100, 1, 10),
      ('short of upside down', _cw170, 2, -10),
      ('past upside down', _cw190, 2, 10),
      ('short of its left side', _cw260, 3, -10),
      ('past its left side', _cw280, 3, 10),
      ('leaning back 45 degrees too', (-1.2046, 6.8314, 6.9367), 0, 10),
      ('under a tenth of a degree', (-0.0086, 9.81, 0), 0, null),
      ('44 degrees', (-6.8146, 7.0567, 0), 0, 44),
      ('46 degrees: no wheel levels it', (-7.0567, 6.8146, 0), 0, null),
      ('on its side, saved as portrait', _cw90, 0, null),
      ('flat, screen up', (-0.5, 0.5, 9.78), 0, null),
      ('flat, screen down', (-0.5, 0.5, -9.78), 0, null),
      ('no gravity', (0, 0, 0), 0, null),
    ];
    for (final (name, up, turns, degrees) in table) {
      final angle = CameraTilt.levelAngle(up: up, quarterTurns: turns);
      expect(
        angle?.degrees,
        degrees == null ? isNull : closeTo(degrees, 0.01),
        reason: name,
      );
    }
  });

  test('a photo that looks back at the user leans the other way', () {
    double? facing((double, double, double) up, int turns) =>
        CameraTilt.levelAngle(
          up: up,
          quarterTurns: turns,
          facesUser: true,
        )?.degrees;
    expect(facing(_cw10, 0), closeTo(-10, 0.01));
    expect(facing(_cw280, 3), closeTo(-10, 0.01));
    expect(facing(_upright, 0), isNull);
  });
}

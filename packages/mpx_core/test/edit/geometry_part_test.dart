import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

const _source = MediaDimensions(4000, 3000);

GeometryPart _kept({
  double x = 2000,
  double y = 1500,
  double width = 1000,
  double height = 800,
  double degrees = 0,
  int quarterTurns = 0,
  bool mirrored = false,
  EditRatio? ratio,
}) => GeometryPart(
  center: SourcePoint(x, y),
  size: SourceSize(width, height),
  angle: EditAngle.degrees(degrees),
  quarterTurns: quarterTurns,
  mirrored: mirrored,
  ratio: ratio,
);

// The four corners of the kept rectangle on the source, by the documented
// meaning: the picture turns by the angle, so the rectangle turns back.
List<(double, double)> _corners(GeometryPart part) {
  final radians = -part.angle.radians;
  final cos = math.cos(radians);
  final sin = math.sin(radians);
  return [
    for (final (sx, sy) in const [(-1, -1), (1, -1), (1, 1), (-1, 1)])
      (
        part.center.x +
            sx * part.size.width / 2 * cos -
            sy * part.size.height / 2 * sin,
        part.center.y +
            sx * part.size.width / 2 * sin +
            sy * part.size.height / 2 * cos,
      ),
  ];
}

void main() {
  group('canonical values', () {
    test('angles that point the same way are one value', () {
      for (final (degrees, canonical) in const [
        (0.0, 0.0),
        (360.0, 0.0),
        (-360.0, 0.0),
        (180.0, 180.0),
        (-180.0, 180.0),
        (270.0, -90.0),
        (-45.0, -45.0),
        (725.0, 5.0),
      ]) {
        expect(EditAngle.degrees(degrees).degrees, canonical);
      }
      expect(EditAngle.radians(math.pi), EditAngle.degrees(180));
      expect(EditAngle.radians(-math.pi / 2), EditAngle.degrees(-90));
      expect(EditAngle.degrees(-90).radians, closeTo(-math.pi / 2, 1e-12));
    });

    test('a point rebuilt from its own coordinates is equal', () {
      final random = math.Random(1);
      for (var i = 0; i < 500; i++) {
        final point = SourcePoint(
          random.nextDouble() * 9000 - 500,
          random.nextDouble() * 9000 - 500,
        );
        expect(SourcePoint(point.x, point.y), point);
      }
    });

    test('noise below the grid does not make two values', () {
      expect(SourcePoint(10 + 1e-9, 20), SourcePoint(10, 20 - 1e-9));
      expect(EditAngle.degrees(12.5 + 1e-9), EditAngle.degrees(12.5));
    });

    test('a value that is not finite is refused', () {
      expect(() => SourcePoint(double.nan, 0), throwsArgumentError);
      expect(() => SourceSize(1, double.infinity), throwsArgumentError);
      expect(() => EditAngle.degrees(double.nan), throwsArgumentError);
    });

    test('a ratio is kept in lowest terms', () {
      expect(EditRatio(1600, 900), EditRatio(16, 9));
      expect(EditRatio(16, 9).inverted, EditRatio(9, 16));
      expect(() => EditRatio(0, 1), throwsArgumentError);
    });
  });

  group('geometry', () {
    test('quarter turns wrap both ways', () {
      expect(_kept(quarterTurns: 4).quarterTurns, 0);
      expect(_kept(quarterTurns: -1).quarterTurns, 3);
      expect(_kept(quarterTurns: 7).quarterTurns, 3);
    });

    test('the whole upright picture is identity, whatever its hint', () {
      final full = GeometryPart.full(_source);
      expect(full.isIdentityOn(_source), isTrue);
      expect(full.withRatio(EditRatio(4, 3)).isIdentityOn(_source), isTrue);
      expect(
        _kept(width: 3999.99, height: 3000.01).isIdentityOn(_source),
        isTrue,
      );
    });

    test('any one change is not identity', () {
      final full = GeometryPart.full(_source);
      for (final changed in [
        full.copyWith(angle: EditAngle.degrees(1)),
        full.copyWith(quarterTurns: 1),
        full.copyWith(mirrored: true),
        full.copyWith(size: SourceSize(3900, 3000)),
      ]) {
        expect(changed.isIdentityOn(_source), isFalse);
      }
      expect(full.isIdentityOn(const MediaDimensions(3000, 4000)), isFalse);
    });

    test('a rectangle that already fits is left as it is', () {
      final part = _kept(degrees: 20, ratio: EditRatio(5, 4));
      expect(part.fittedTo(_source), same(part));
    });

    test('one past an edge is shifted, keeping its size', () {
      expect(_kept(x: 100, y: 2990).fittedTo(_source), _kept(x: 500, y: 2600));
    });

    test('one too large is scaled in its own ratio', () {
      final fitted = _kept(width: 8000, height: 3000).fittedTo(_source);
      expect(fitted.size, SourceSize(4000, 1500));
      expect(fitted.center, SourcePoint(2000, 1500));
    });

    test('random rectangles end inside the picture, and stay put after', () {
      final random = math.Random(7);
      for (var i = 0; i < 2000; i++) {
        final part = _kept(
          x: random.nextDouble() * 6000 - 1000,
          y: random.nextDouble() * 5000 - 1000,
          width: 20 + random.nextDouble() * 6000,
          height: 20 + random.nextDouble() * 6000,
          degrees: random.nextDouble() * 180 - 90,
        );
        final fitted = part.fittedTo(_source);
        for (final (x, y) in _corners(fitted)) {
          expect(x, inInclusiveRange(-0.1, 4000.1));
          expect(y, inInclusiveRange(-0.1, 3000.1));
        }
        expect(fitted.fittedTo(_source), fitted);
        final ratio = part.size.width / part.size.height;
        expect(
          fitted.size.width / fitted.size.height,
          closeTo(ratio, ratio * 0.01),
        );
      }
    });
  });
}

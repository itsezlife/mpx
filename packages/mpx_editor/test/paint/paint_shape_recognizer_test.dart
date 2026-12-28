import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/src/paint/paint_shape_recognizer.dart';

/// Lines as a hand draws them: through [corners], in steps of about 5 pixels,
/// each off by up to [tremble].
List<Offset> _hand(List<Offset> corners, {int seed = 1, double tremble = 2}) {
  final random = math.Random(seed);
  double off() => (random.nextDouble() * 2 - 1) * tremble;
  final line = <Offset>[];
  for (var i = 1; i < corners.length; i++) {
    final way = corners[i] - corners[i - 1];
    final steps = math.max(1, way.distance ~/ 5);
    for (var step = 0; step < steps; step++) {
      line.add(corners[i - 1] + way * (step / steps) + Offset(off(), off()));
    }
  }
  return [...line, corners.last];
}

List<Offset> _turned(List<Offset> line, double degrees) => [
  for (final point in line)
    Offset.fromDirection(
      point.direction + degrees * math.pi / 180,
      point.distance,
    ),
];

List<Offset> _oval({
  double width = 120,
  double height = 120,
  double from = 0,
  double turns = 1,
}) => [
  for (var i = 0; i <= 60; i++)
    Offset.fromDirection(
      (from + turns * i / 60) * 2 * math.pi,
    ).scale(width / 2, height / 2),
];

const _box = [
  Offset(-80, -50),
  Offset(80, -50),
  Offset(80, 50),
  Offset(-80, 50),
  Offset(-80, -46),
];

final _star = [
  for (var i = 0; i <= 5; i++)
    Offset.fromDirection(i * 4 * math.pi / 5 - math.pi / 2, 70),
];

final _starOutline = [
  for (var i = 0; i <= 10; i++)
    Offset.fromDirection(i * math.pi / 5 - math.pi / 2, i.isEven ? 70 : 30),
];

const _arrow = [
  Offset(-90, 0),
  Offset(90, 0),
  Offset(55, -26),
  Offset(90, 0),
  Offset(55, 26),
];

const _bubble = [
  Offset(-70, -50),
  Offset(70, -50),
  Offset(70, 22),
  Offset(42, 22),
  Offset(50, 50),
  Offset(10, 22),
  Offset(-70, 22),
  Offset(-70, -48),
];

void main() {
  PaintShapeKind? kindOf(List<Offset> line) =>
      PaintShapeRecognizer.recognize(line)?.kind;

  group('takes', () {
    final drawn = <String, (PaintShapeKind, List<Offset>)>{
      'a circle': (PaintShapeKind.ellipse, _oval()),
      'a circle begun at its side': (PaintShapeKind.ellipse, _oval(from: 0.3)),
      'one drawn the other way': (
        PaintShapeKind.ellipse,
        _oval().reversed.toList(),
      ),
      'a flat ellipse': (PaintShapeKind.ellipse, _oval(width: 200, height: 70)),
      'a circle not quite closed': (PaintShapeKind.ellipse, _oval(turns: 0.9)),
      'a circle closed too far': (PaintShapeKind.ellipse, _oval(turns: 1.08)),
      'a rectangle': (PaintShapeKind.rectangle, _box),
      'a rectangle, the other way': (
        PaintShapeKind.rectangle,
        _box.reversed.toList(),
      ),
      'a rectangle begun in the middle of a side': (
        PaintShapeKind.rectangle,
        [
          const Offset(0, -50),
          ..._box.skip(1).take(3),
          _box[0],
          const Offset(-4, -50),
        ],
      ),
      'a rectangle a little turned': (
        PaintShapeKind.rectangle,
        _turned(_box, 6),
      ),
      'a star in five lines': (PaintShapeKind.star, _star),
      'a star turned': (PaintShapeKind.star, _turned(_star, 25)),
      'the outline of a star': (PaintShapeKind.star, _starOutline),
      'an arrow': (PaintShapeKind.arrow, _arrow),
      for (final turn in const [45.0, 90.0, 200.0])
        'an arrow turned by $turn': (
          PaintShapeKind.arrow,
          _turned(_arrow, turn),
        ),
      'a bubble': (PaintShapeKind.bubble, _bubble),
      'a bubble that points left': (
        PaintShapeKind.bubble,
        [for (final point in _bubble) point.scale(-1, 1)],
      ),
    };
    for (final MapEntry(key: name, value: (kind, line)) in drawn.entries) {
      test(name, () {
        for (var seed = 0; seed < 20; seed++) {
          expect(kindOf(_hand(line, seed: seed)), kind, reason: 'hand $seed');
        }
      });
    }
  });

  group('leaves alone', () {
    final drawn = <String, List<Offset>>{
      'a line': const [Offset.zero, Offset(200, 0)],
      'a slanted line': const [Offset.zero, Offset(140, 120)],
      'an arc': _oval(turns: 0.5),
      'a hook': const [Offset.zero, Offset(0, 100), Offset(60, 100)],
      'a tick': const [Offset.zero, Offset(40, 50), Offset(120, -60)],
      'a zigzag': const [
        Offset.zero,
        Offset(30, 60),
        Offset(60, 0),
        Offset(90, 60),
        Offset(120, 0),
      ],
      'a wave': [
        for (var i = 0; i <= 60; i++)
          Offset(i * 4.0, math.sin(i / 60 * 4 * math.pi) * 30),
      ],
      'a spiral': [
        for (var i = 0; i <= 120; i++)
          Offset.fromDirection(i / 120 * 6 * math.pi, i / 2),
      ],
      'an eight': [
        for (var i = 0; i <= 60; i++)
          Offset(
            math.sin(i / 60 * 4 * math.pi) * 40,
            math.sin(i / 60 * 2 * math.pi) * 80,
          ),
      ],
      'a triangle': const [
        Offset(0, -60),
        Offset(60, 50),
        Offset(-60, 50),
        Offset(0, -60),
      ],
    };
    for (final MapEntry(key: name, value: line) in drawn.entries) {
      test(name, () {
        for (var seed = 0; seed < 20; seed++) {
          expect(kindOf(_hand(line, seed: seed)), isNull, reason: 'hand $seed');
        }
      });
    }

    test('a dot and nothing', () {
      expect(kindOf(const [Offset(3, 3)]), isNull);
      expect(kindOf(const [Offset(3, 3), Offset(3, 3)]), isNull);
    });
  });

  test('the shape lies where it was drawn', () {
    final ellipse = PaintShapeRecognizer.recognize(
      _hand(_oval(width: 160, height: 100)),
    )!;
    expect(ellipse.box.width, closeTo(160, 5));
    expect(ellipse.box.height, closeTo(100, 5));

    final arrow = PaintShapeRecognizer.recognize(_hand(_turned(_arrow, 90)))!;
    expect((arrow.tail! - const Offset(0, -90)).distance, lessThan(5));
    expect((arrow.tip! - const Offset(0, 90)).distance, lessThan(8));
    expect(arrow.headLength, closeTo(44, 8));

    final star = PaintShapeRecognizer.recognize(_hand(_turned(_star, 20)))!;
    expect(star.box.center.distance, lessThan(5));
    expect(star.box.width / 2, closeTo(70, 6));
    expect(star.angle, closeTo(20 * math.pi / 180, 0.08));

    final bubble = PaintShapeRecognizer.recognize(_hand(_bubble))!;
    expect(bubble.box.bottom, closeTo(22, 6));
    expect((bubble.tail! - const Offset(50, 50)).distance, lessThan(8));
  });
}

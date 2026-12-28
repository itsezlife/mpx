import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';

void main() {
  const dynamics = StrokeDynamics(slow: 0.5, fast: 1, fastSpeed: 1);

  List<double> xs(StrokeSampler sampler) => [
    for (final point in sampler.path.points) point.x,
  ];

  test('points nearer than a step are left out, the last one never', () {
    final sampler = StrokeSampler(start: Offset.zero, scale: 1, step: 5);
    for (var x = 1; x <= 12; x++) {
      sampler.add(Offset(x.toDouble(), 0));
    }

    expect(xs(sampler), [0, 5, 10, 12]);
  });

  test('a step is on screen: zoomed in, points lie closer in the picture', () {
    final sampler = StrokeSampler(start: Offset.zero, scale: 2, step: 5);
    for (var x = 1; x <= 12; x++) {
      sampler.add(Offset(x / 2, 0));
    }

    expect(xs(sampler), [0, 2.5, 5, 6]);
  });

  test('a pointer that trembles in place is a dot where it came down', () {
    final sampler = StrokeSampler(
      start: const Offset(7, 7),
      scale: 1,
      step: 5,
      dynamics: dynamics,
    )..add(const Offset(9, 8), time: const Duration(milliseconds: 90));

    expect(sampler.hasMoved, isFalse);
    expect(xs(sampler), [7]);
    expect(sampler.path.points.single.width, 1);
  });

  test('a fast hand is wide, a slow one thin, and it swells between', () {
    final sampler = StrokeSampler(
      start: Offset.zero,
      scale: 1,
      step: 1,
      dynamics: dynamics,
    );
    var time = 0;
    void draw(int points, double way) {
      for (var i = 0; i < points; i++) {
        time += 10;
        sampler.add(
          Offset(sampler.path.points.last.x + way, 0),
          time: Duration(milliseconds: time),
        );
      }
    }

    double width() => sampler.path.points.last.width;

    draw(1, 10);
    expect(width(), 1);
    expect(sampler.path.points.first.width, 1);
    draw(1, 1);
    expect(width(), closeTo(0.92, 0.01));
    draw(20, 1);
    expect(width(), closeTo(0.55, 0.01));
  });

  test('a pen is as wide as it presses, from its first point', () {
    final sampler = StrokeSampler(
      start: Offset.zero,
      scale: 1,
      step: 1,
      dynamics: dynamics,
      pressure: 0,
    )..add(const Offset(10, 0), pressure: 1);

    expect(
      [for (final point in sampler.path.points) point.width],
      [closeTo(0.1, 0.01), 1],
    );
  });

  test('without dynamics the width is even', () {
    final sampler = StrokeSampler(
      start: Offset.zero,
      scale: 1,
      step: 1,
      pressure: 0.2,
    )..add(const Offset(10, 0), pressure: 0.9);

    expect([for (final point in sampler.path.points) point.width], [1, 1]);
  });

  test('a straight line goes from where the hand was to where it is, with '
      'corners at both ends, and the hand goes on from there', () {
    List<(double, double)> placesOf(StrokeSampler sampler) => [
      for (final point in sampler.path.points) (point.x, point.y),
    ];
    final sampler = StrokeSampler(start: Offset.zero, scale: 1, step: 5)
      ..add(const Offset(10, 0))
      ..add(const Offset(12, 0))
      ..lineTo(const Offset(20, 8))
      ..lineTo(const Offset(40, 28));
    const line = [
      (0.0, 0.0),
      (10.0, 0.0),
      (12.0, 0.0),
      (12.0, 0.0),
      (40.0, 28.0),
    ];
    expect(placesOf(sampler), line);

    sampler.add(const Offset(50, 28));
    expect(placesOf(sampler), [...line, (40, 28), (50, 28)]);
  });

  test('a straight line may be the whole stroke, or no more than a dot', () {
    final sampler = StrokeSampler(start: Offset.zero, scale: 1, step: 5)
      ..lineTo(const Offset(3, 0));
    expect(sampler.hasMoved, isFalse);
    expect(sampler.path.points, hasLength(1));

    sampler.lineTo(const Offset(30, 0));
    expect(sampler.path.points, hasLength(2));
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

const _red = EditColor(0xFFFF0000);
const _blue = EditColor(0x800000FF);

StrokePath _path([int count = 3]) => StrokePath([
  for (var i = 0; i < count; i++)
    StrokePoint(10.0 * i, 5.0 * i, width: 0.6 + 0.1 * (i % 4)),
]);

ShapeBox _box() => ShapeBox(
  center: SourcePoint(100, 100),
  radiusX: 40,
  radiusY: 30,
  angle: EditAngle.degrees(15),
);

void main() {
  test('strokes and shapes keep one drawing order', () {
    final stroke = PaintItem.stroke(
      brush: PaintBrush.pen,
      color: _red,
      size: 12,
      path: _path(),
    );
    final shape = PaintItem.figure(
      kind: FigureKind.star,
      box: _box(),
      color: _blue,
      thickness: 4,
      filled: false,
    );
    expect(PaintPart([stroke, shape]).items, [stroke, shape]);
    expect(PaintPart([stroke, shape]), isNot(PaintPart([shape, stroke])));
  });

  test('equal content is equal, hash included', () {
    PaintPart part() => PaintPart([
      PaintItem.stroke(
        brush: PaintBrush.marker,
        color: _red,
        size: 12,
        path: _path(200),
      ),
      PaintItem.bubble(
        box: _box(),
        tail: SourcePoint(150, 200),
        rounding: 8,
        color: _blue,
        thickness: 2,
        filled: true,
      ),
    ]);
    expect(part(), part());
    expect(part().hashCode, part().hashCode);
  });

  test('a tap is a stroke; a stroke without points is nothing', () {
    PaintPart part(int points) => PaintPart([
      PaintItem.stroke(
        brush: PaintBrush.arrow,
        color: _red,
        size: 12,
        path: _path(points),
      ),
    ]);
    expect(part(0).isIdentity, isTrue);
    expect(part(1).items, hasLength(1));
  });

  test('a brush without a colour of its own ignores the one given', () {
    PaintItem stroke(PaintBrush brush, EditColor color) =>
        PaintItem.stroke(brush: brush, color: color, size: 12, path: _path());
    for (final brush in PaintBrush.values) {
      expect(
        stroke(brush, _red) == stroke(brush, _blue),
        brush == PaintBrush.eraser || brush == PaintBrush.blur,
        reason: brush.name,
      );
    }
  });

  test('the part does not follow the list it was made from', () {
    final items = [
      PaintItem.stroke(
        brush: PaintBrush.pen,
        color: _red,
        size: 1,
        path: _path(),
      ),
    ];
    final part = PaintPart(items);
    items.clear();
    expect(part.items, hasLength(1));
    expect(part.items.clear, throwsUnsupportedError);
  });

  test('a rounding belongs to the rectangle alone', () {
    PaintShape$Figure figure(FigureKind kind) => PaintShape$Figure(
      kind: kind,
      box: _box(),
      rounding: 9,
      color: _red,
      thickness: 2,
      filled: false,
    );
    expect(figure(FigureKind.rectangle).rounding, 9);
    expect(figure(FigureKind.ellipse).rounding, 0);
    expect(figure(FigureKind.star).rounding, 0);
  });

  test('an arrow bends by at most 0.35 of its length', () {
    PaintShape$Arrow arrow(double bend) => PaintShape$Arrow(
      tail: SourcePoint(0, 0),
      tip: SourcePoint(100, 0),
      bend: bend,
      headLength: 20,
      color: _red,
      thickness: 4,
    );
    expect(arrow(0).middle, SourcePoint(50, 0));
    // Positive bends to the right of the direction it points in.
    expect(arrow(0.2).middle, SourcePoint(50, 20));
    expect(arrow(3).middle, SourcePoint(50, 35));
    expect(arrow(-3).middle, SourcePoint(50, -35));
  });
}

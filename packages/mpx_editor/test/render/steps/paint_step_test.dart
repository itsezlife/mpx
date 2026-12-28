import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../../golden_baseline.dart';
import '../render_fixtures.dart';

const _white = EditColor(0xFFFFFFFF);
const _black = EditColor(0xFF000000);

PaintItem _stroke(
  List<(double, double)> points, {
  PaintBrush brush = PaintBrush.pen,
  EditColor color = _black,
  double size = 8,
}) => PaintItem.stroke(
  brush: brush,
  color: color,
  size: size,
  path: StrokePath([for (final (x, y) in points) StrokePoint(x, y)]),
);

PaintItem _figure(FigureKind kind, {bool filled = false, int alpha = 255}) =>
    PaintItem.figure(
      kind: kind,
      box: ShapeBox(center: SourcePoint(40, 30), radiusX: 20, radiusY: 20),
      color: EditColor(alpha << 24),
      thickness: 4,
      filled: filled,
    );

Future<PixelImage> _still(
  List<PaintItem> items, {
  GeometryPart? geometry,
  OutputSpec output = const OutputSpec(),
}) => RenderFixtures.still(
  RenderFixtures.recipe(paint: PaintPart(items), geometry: geometry),
  output: output,
);

/// One of every way to paint, by name.
final Map<String, List<PaintItem>> _cases = {
  for (final brush in PaintBrush.values)
    if (brush != PaintBrush.eraser)
      brush.name: [
        _stroke(brush: brush, [(12, 12), (40, 48), (66, 20), (20, 30)]),
      ],
  'eraser': [
    _stroke([(10, 30), (70, 30)], size: 20),
    _stroke([(40, 10), (40, 50)], brush: PaintBrush.eraser, size: 12),
  ],
  for (final kind in FigureKind.values) ...{
    kind.name: [_figure(kind)],
    '${kind.name}_filled': [_figure(kind, filled: true, alpha: 128)],
  },
  'bubble': [
    PaintItem.bubble(
      box: ShapeBox(center: SourcePoint(36, 24), radiusX: 24, radiusY: 14),
      tail: SourcePoint(62, 54),
      rounding: 6,
      color: _black,
      thickness: 3,
      filled: false,
    ),
  ],
  'arrow_shape': [
    PaintItem.arrow(
      tail: SourcePoint(10, 50),
      tip: SourcePoint(70, 20),
      bend: 0.3,
      headLength: 14,
      color: _black,
      thickness: 4,
    ),
  ],
};

void main() {
  useGoldenBaselines('test/render/steps/paint_step_test.dart');

  group('brushes', () {
    test('a pen covers what is below in its colour', () async {
      final pixels = await _still([
        _stroke([(10, 15), (30, 15)], color: _white),
      ]);

      expect(pixels.letterAt(20, 15), 'W');
      expect(pixels.letterAt(20, 25), 'R');
    });

    test('a marker shows what is below, no darker where it crosses itself, '
        'and darker where another one does', () async {
      final crossing = _stroke(
        [(8, 8), (30, 8), (30, 24), (18, 24), (18, 2)],
        brush: PaintBrush.marker,
        size: 4,
      );
      final once = await _still([crossing]);
      final twice = await _still([crossing, crossing]);

      // 40 % of black over red, where the line is single and where it is not.
      for (final (x, y) in const [(24, 8), (18, 8), (18, 16)]) {
        expect(once.at(x, y)[0], closeTo(153, 2), reason: '$x, $y');
      }
      expect(twice.at(24, 8)[0], closeTo(92, 2));
    });

    test('a neon line is white inside a glow of its colour', () async {
      final pixels = await _still([
        _stroke(
          [(10, 15), (35, 15)],
          brush: PaintBrush.neon,
          color: const EditColor(0xFF0000FF),
        ),
      ]);

      expect(pixels.letterAt(20, 15), 'W');
      final [red, _, blue, _] = pixels.at(20, 19);
      expect(blue, greaterThan(100));
      expect(red, lessThan(160));
      expect(pixels.letterAt(20, 28), 'R');
    });

    test('an arrow has a head at its end, and none when it is a dot', () async {
      final line = await _still([
        _stroke(
          [(4, 15), (20, 15), (34, 15)],
          brush: PaintBrush.arrow,
          size: 4,
        ),
      ]);
      expect(line.at(26, 11), [0, 0, 0, 255]);
      expect(line.at(26, 19), [0, 0, 0, 255]);
      expect(line.letterAt(12, 11), 'R');

      final dot = await _still([
        _stroke([(20, 15)], brush: PaintBrush.arrow, size: 4),
      ]);
      expect(dot.at(20, 15), [0, 0, 0, 255]);
      for (final (x, y) in const [(14, 15), (26, 15), (20, 9), (20, 21)]) {
        expect(dot.letterAt(x, y), 'R', reason: '$x, $y');
      }
    });

    test('an eraser takes strokes and shapes before it, not the picture, and '
        'nothing painted after', () async {
      final eraser = _stroke(
        [(20, 2), (20, 28)],
        brush: PaintBrush.eraser,
        size: 6,
      );
      final pixels = await _still([
        _stroke([(4, 8), (36, 8)], color: _white),
        PaintItem.figure(
          kind: FigureKind.rectangle,
          box: ShapeBox(center: SourcePoint(20, 20), radiusX: 14, radiusY: 4),
          color: _white,
          thickness: 0,
          filled: true,
        ),
        eraser,
        _stroke([(20, 26)], color: _white, size: 4),
      ]);

      expect(pixels.letterAt(10, 8), 'W');
      expect(pixels.letterAt(20, 8), 'R');
      expect(pixels.letterAt(10, 20), 'W');
      expect(pixels.letterAt(20, 20), 'R');
      expect(pixels.letterAt(20, 25), 'W');
    });

    test('a blur stroke shows the picture below it blurred, and nothing '
        'beside it', () async {
      final sharp = await _still([]);
      final pixels = await _still([
        _stroke([(4, 15), (76, 15)], brush: PaintBrush.blur, size: 10),
      ]);

      // Where red meets green.
      final [red, green, _, alpha] = pixels.at(40, 15);
      expect(red, inInclusiveRange(40, 215));
      expect(green, inInclusiveRange(40, 215));
      expect(alpha, 255);
      expect(sharp.letterAt(40, 15), 'G');
      expect(pixels.at(40, 25), sharp.at(40, 25));
      // Far from any edge blur changes nothing.
      expect(pixels.letterAt(20, 15), 'R');
    });

    test('a blur stroke covers paint under it, and an eraser and paint over it '
        'work as on any other', () async {
      final blur = _stroke(
        [(4, 15), (76, 15)],
        brush: PaintBrush.blur,
        size: 10,
      );
      final covered = await _still([
        _stroke([(20, 2), (20, 28)], color: _white),
        blur,
        _stroke([(60, 15)], color: _white, size: 4),
      ]);
      expect(covered.letterAt(20, 15), 'R');
      expect(covered.letterAt(20, 5), 'W');
      expect(covered.letterAt(60, 15), 'W');

      final erased = await _still([
        blur,
        _stroke([(40, 2), (40, 28)], brush: PaintBrush.eraser),
      ]);
      expect(erased.letterAt(40, 15), 'G');
      expect(erased.letterAt(39, 15), 'R');
    });

    test('a blur stroke follows what is below: an adjustment changes it too, '
        'in a preview that had it kept', () async {
      final paint = PaintPart([
        _stroke([(4, 15), (76, 15)], brush: PaintBrush.blur, size: 10),
        for (var i = 0; i < 12; i++) _stroke([(10.0 + i, 50)], size: 2),
      ]);
      EditRecipe recipe(double exposure) => RenderFixtures.recipe(
        paint: paint,
        adjust: AdjustPart(values: {AdjustTool.exposure: exposure}),
      );
      final image = RenderFixtures.quarters();
      addTearDown(image.dispose);
      final preview = await EditPreview.load(
        EditSource.image(image),
        recipe: recipe(0.5),
        maxSide: 80,
      );
      addTearDown(preview.dispose);
      await RenderFixtures.shown(preview);
      // One more: the strokes under it are folded into an image.
      preview.recipe = RenderFixtures.recipe(
        paint: PaintPart([
          ...paint.items,
          _stroke([(70, 50)]),
        ]),
        adjust: AdjustPart(values: const {AdjustTool.exposure: 0.5}),
      );
      await RenderFixtures.shown(preview);
      preview.recipe = recipe(-0.8);
      while (!preview.isSettled) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }

      final shown = await RenderFixtures.shown(preview);
      final still = await RenderFixtures.still(recipe(-0.8));
      for (final x in const [20, 38, 40, 42, 60]) {
        for (var channel = 0; channel < 4; channel++) {
          expect(
            shown.at(x, 15)[channel],
            closeTo(still.at(x, 15)[channel], 2),
            reason: '$x',
          );
        }
      }
    });
  });

  group('shapes', () {
    test('an outline leaves its inside, a filled one does not', () async {
      for (final kind in FigureKind.values) {
        final outline = await _still([_figure(kind)]);
        final filled = await _still([_figure(kind, filled: true)]);

        // All three touch the top of their box; the middle is inside.
        expect(outline.at(40, 11), [0, 0, 0, 255], reason: kind.name);
        expect(outline.at(38, 28), isNot([0, 0, 0, 255]), reason: kind.name);
        expect(filled.at(38, 28), [0, 0, 0, 255], reason: kind.name);
        expect(filled.letterAt(4, 4), 'R', reason: kind.name);
      }
    });

    test('a see-through shape is one tone: its line does not lie over its '
        'inside', () async {
      final pixels = await _still([
        _figure(FigureKind.rectangle, filled: true, alpha: 128),
      ]);

      // The inside, the inner half of the line, the outer half.
      for (final x in const [30, 21, 19]) {
        expect(pixels.at(x, 20)[0], closeTo(127, 2), reason: '$x');
      }
    });

    test('a shape turns about its centre', () async {
      final pixels = await _still([
        PaintItem.figure(
          kind: FigureKind.rectangle,
          box: ShapeBox(
            center: SourcePoint(40, 30),
            radiusX: 24,
            radiusY: 3,
            angle: EditAngle.degrees(90),
          ),
          color: _white,
          thickness: 0,
          filled: true,
        ),
      ]);

      expect(pixels.letterAt(40, 10), 'W');
      expect(pixels.letterAt(40, 50), 'W');
      expect(pixels.letterAt(20, 28), 'R');
    });

    test('a bubble is open into its tail', () async {
      final pixels = await _still(_cases['bubble']!);

      // On the way from the middle to the tail, across the body's edge.
      expect(pixels.letterAt(45, 37), isNot('?'));
      expect(pixels.at(61, 53), [0, 0, 0, 255]);
    });

    test(
      'an arrow passes through its middle and is solid at its head',
      () async {
        final item = _cases['arrow_shape']!.single as PaintShape$Arrow;
        final pixels = await _still([item]);

        expect(pixels.at(item.middle.x.floor(), item.middle.y.floor()), [
          0,
          0,
          0,
          255,
        ]);
        expect(pixels.at(11, 49), [0, 0, 0, 255]);
        expect(pixels.at(68, 20), [0, 0, 0, 255]);
      },
    );
  });

  test('paint lies in the picture: a crop, a turn and a flip take it along, '
      'and the output\'s size draws it anew', () async {
    final items = [
      _stroke([(10, 15), (30, 15)], color: _white),
    ];
    final turned = await _still(
      items,
      geometry: GeometryPart(
        center: SourcePoint(40, 30),
        size: SourceSize(80, 60),
        quarterTurns: 1,
      ),
    );
    // The top left goes to the top right.
    expect(turned.letterAt(60 - 15, 20), 'W');

    final large = await _still(
      items,
      output: const OutputSpec(maxSide: 320, upscale: true),
    );
    // Four times larger, the line's edge is still one pixel wide.
    final across = [for (var y = 70; y < 82; y++) large.at(80, y)[1]];
    expect(
      across.where((green) => green > 8 && green < 247).length,
      lessThan(3),
    );
  });

  group('the same paint gives the same pixels', () {
    test('twice as a still, to the byte', () async {
      final items = [for (final items in _cases.values) ...items];

      expect((await _still(items)).rgba, (await _still(items)).rgba);
    });

    test('in the preview and in the still, but for rounding', () async {
      for (final MapEntry(key: name, value: items) in _cases.entries) {
        final image = RenderFixtures.quarters();
        final preview = await EditPreview.load(
          EditSource.image(image),
          recipe: RenderFixtures.recipe(paint: PaintPart(items)),
          maxSide: 80,
        );
        addTearDown(image.dispose);
        addTearDown(preview.dispose);

        final shown = (await RenderFixtures.shown(preview)).rgba;
        final still = (await _still(items)).rgba;
        expect(shown, hasLength(still.length), reason: name);
        // On some processors an edge's blend is rounded to the next value.
        expect(
          [for (var i = 0; i < still.length; i++) (shown[i] - still[i]).abs()],
          everyElement(lessThanOrEqualTo(1)),
          reason: name,
        );
      }
    });
  });

  for (final MapEntry(key: name, value: items) in _cases.entries) {
    test('golden $name', () async {
      await RenderGoldens.expectMatch(
        await _still(
          items,
          output: const OutputSpec(maxSide: 240, upscale: true),
        ),
        'paint_$name',
      );
    });
  }
}

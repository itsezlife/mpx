import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import 'paint_driver.dart';

void main() {
  const codec = PaintSettingsCodec();
  const blue = EditColor(0xFF0A84FF);

  PaintController open(
    EditorMemory memory, {
    PaintBrush? brush,
    Map<PaintBrush, PaintTool> tools = const {},
  }) {
    final paint = PaintController(
      source: PaintDriver.picture,
      memory: memory,
      brush: brush,
      tools: tools,
    );
    addTearDown(paint.dispose);
    return paint;
  }

  test('the next paint opens with the brush, and each brush with the colour '
      'and size it had', () async {
    final memory = FakeEditorMemory();
    open(memory)
      ..setColor(blue)
      ..setBrush(PaintBrush.neon)
      ..setSize(0.9)
      ..setFillsShapes(fills: true);
    await pumpEventQueue();

    final next = open(memory);
    expect(next.value.brush, PaintBrush.pen);
    await pumpEventQueue();
    expect(next.value.brush, PaintBrush.neon);
    expect(next.value.tool.size, 0.9);
    expect(next.value.tools[PaintBrush.pen]!.color, blue);
    expect(next.value.fillsShapes, isTrue);
    expect(
      next.value.tools[PaintBrush.marker],
      PaintController.standardTools[PaintBrush.marker],
    );
  });

  test('a colour still being chosen is not kept', () async {
    final memory = FakeEditorMemory();
    final paint = open(memory);
    for (var i = 0; i < 20; i++) {
      paint.setColor(EditColor(0xFF000000 + i), isDone: false);
    }
    await pumpEventQueue();
    expect(memory.writes, isEmpty);

    paint.setColor(blue);
    await pumpEventQueue();
    expect(memory.writes, hasLength(1));
  });

  test('what the host gives counts before what is remembered, and what the '
      'user sets before both', () async {
    final memory = FakeEditorMemory({
      'paint.tools': codec.encode(
        PaintSettings(
          brush: PaintBrush.neon,
          tools: {
            PaintBrush.pen: PaintTool(color: blue, size: 1),
            PaintBrush.marker: PaintTool(color: blue, size: 1),
          },
          fillsShapes: false,
        ),
      ),
    });
    final given = PaintTool(color: const EditColor(0xFFFFFFFF), size: 0);
    final paint = open(
      memory,
      brush: PaintBrush.marker,
      tools: {PaintBrush.marker: given},
    );
    await pumpEventQueue();
    expect(paint.value.brush, PaintBrush.marker);
    expect(paint.value.tool, given);
    expect(paint.value.tools[PaintBrush.pen]!.color, blue);

    final quick = open(memory)..setBrush(PaintBrush.eraser);
    await pumpEventQueue();
    expect(quick.value.brush, PaintBrush.eraser);
  });

  test(
    'a store that fails or holds nonsense is told, and stops nothing',
    () async {
      final reported = <FlutterErrorDetails>[];
      final before = FlutterError.onError;
      FlutterError.onError = reported.add;
      addTearDown(() => FlutterError.onError = before);

      final paint = open(FakeEditorMemory({'paint.tools': '{"brush": 3}'}));
      await pumpEventQueue();
      expect(reported.single.exception, isFormatException);
      expect(paint.value.brush, PaintBrush.pen);
      paint.setBrush(PaintBrush.neon);
      expect(paint.value.brush, PaintBrush.neon);
    },
  );

  test('settings that come after the paint is gone change nothing', () async {
    final paint = PaintController(
      source: PaintDriver.picture,
      memory: FakeEditorMemory({
        'paint.tools': codec.encode(
          const PaintSettings(
            brush: PaintBrush.neon,
            tools: {},
            fillsShapes: false,
          ),
        ),
      }),
    )..dispose();
    await pumpEventQueue();
    expect(paint.value.brush, PaintBrush.pen);
  });

  group('the codec', () {
    final settings = PaintSettings(
      brush: PaintBrush.marker,
      tools: {
        for (final brush in PaintBrush.values)
          brush: PaintTool(color: blue, size: 0.3),
      },
      fillsShapes: true,
    );

    test('reads what it wrote', () {
      expect(codec.decode(codec.encode(settings)), settings);
    });

    test('leaves out a brush it does not know', () {
      final later = codec.encode(settings).replaceAll('"neon"', '"spray"');
      expect(codec.decode(later).tools, isNot(contains(PaintBrush.neon)));
      expect(codec.decode(later).tools, contains(PaintBrush.pen));
    });

    test('names the field that is wrong', () {
      for (final (input, field) in const [
        ('[]', 'settings'),
        ('{}', 'brush'),
        ('{"brush":"spray"}', 'brush'),
        ('{"brush":"pen"}', 'fills'),
        ('{"brush":"pen","fills":true}', 'tools'),
        ('{"brush":"pen","fills":true,"tools":{"pen":1}}', 'tools.pen'),
        (
          '{"brush":"pen","fills":true,"tools":{"pen":{"color":"x"}}}',
          'tools.pen.color',
        ),
        (
          '{"brush":"pen","fills":true,"tools":{"pen":{"color":1}}}',
          'tools.pen.size',
        ),
      ]) {
        expect(
          () => codec.decode(input),
          throwsA(
            isFormatException.having(
              (error) => error.message,
              'message',
              startsWith('$field:'),
            ),
          ),
          reason: input,
        );
      }
    });
  });
}

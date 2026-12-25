import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'fake_tool.dart';

// An 800 x 600 picture in a 400 x 500 canvas whose lower 100 are bars: whole,
// it is 400 x 300 at (0, 50).
const _source = MediaDimensions(800, 600);
const _center = Offset(200, 200);

EditCanvasController _canvas({
  CanvasTool? tool,
  EditCanvasPolicy policy = EditCanvasPolicy.$Mobile,
  GeometryPart? geometry,
}) => EditCanvasController(
  frame: EditFrame(_source, geometry),
  policy: policy,
  tool: tool,
)..layout(const Size(400, 500), padding: const EdgeInsets.only(bottom: 100));

extension on EditCanvasController {
  Rect get result => view.value!.result;
  double get zoom => view.value!.zoom;

  void down(int id, Offset at) => pointerDown(CanvasPointer(id, at));
  void move(int id, Offset at) => pointerMove(CanvasPointer(id, at));
  void up(int id) => pointerUp(CanvasPointer(id, Offset.zero));

  /// Two fingers about [focus] that part [scale] times, left down.
  void pinch(double scale, {Offset focus = _center}) {
    const reach = Offset(50, 0);
    down(1, focus - reach);
    down(2, focus + reach);
    move(1, focus - reach * scale);
    move(2, focus + reach * scale);
  }

  void lift() {
    up(1);
    up(2);
  }

  void settle() {
    for (var i = 0; needsFrames.value && i < 500; i++) {
      advance(const Duration(milliseconds: 10));
    }
  }
}

void main() {
  group('the view', () {
    test('the result lies whole in what the bars leave', () {
      final canvas = _canvas();
      expect(canvas.result, const Rect.fromLTWH(0, 50, 400, 300));
      expect(canvas.zoom, 1);
      expect(canvas.view.value!.area, const Rect.fromLTWH(0, 0, 400, 400));
      expect(canvas.view.value!.toSource(_center), const Offset(400, 300));
    });

    test('it follows the crop: a turned half', () {
      final canvas = _canvas(
        geometry: GeometryPart(
          center: SourcePoint(200, 300),
          size: SourceSize(400, 600),
          quarterTurns: 1,
        ),
      );
      // 600 x 400 in 400 x 400.
      expect(
        canvas.result,
        rectMoreOrLessEquals(
          const Rect.fromLTRB(0, 200 - 400 / 3, 400, 200 + 400 / 3),
        ),
      );
      expect(
        canvas.view.value!.toCanvas(const Offset(0, 600)),
        offsetMoreOrLessEquals(canvas.result.topLeft),
      );
    });

    test('there is none before a layout and after the canvas is gone', () {
      final tool = FakeTool();
      final canvas = EditCanvasController(
        frame: EditFrame(_source, null),
        tool: tool,
      );
      expect(canvas.view.value, isNull);
      expect(tool.log, isEmpty);
      canvas
        ..layout(const Size(400, 400))
        ..layout(null);
      expect(tool.log, ['view', 'left']);
      expect(canvas.view.value, isNull);
    });

    test('padding larger than the canvas leaves no view', () {
      final canvas = _canvas()
        ..layout(const Size(50, 50), padding: const EdgeInsets.all(40));
      expect(canvas.view.value, isNull);
    });
  });

  group('two fingers', () {
    test('zoom about the place between them', () {
      final canvas = _canvas()..pinch(2);
      expect(canvas.zoom, moreOrLessEquals(2));
      expect(
        canvas.view.value!.toSource(_center),
        offsetMoreOrLessEquals(const Offset(400, 300)),
      );
      canvas.lift();
      expect(canvas.needsFrames.value, isFalse);
      expect(canvas.zoom, moreOrLessEquals(2));
    });

    test('past the largest zoom it comes back to it', () {
      final canvas = _canvas()..pinch(3.8);
      expect(canvas.zoom, moreOrLessEquals(3.8));
      canvas
        ..lift()
        ..settle();
      expect(canvas.zoom, 3);
    });

    test('smaller than whole it comes back whole', () {
      final canvas = _canvas()..pinch(0.5, focus: const Offset(100, 100));
      expect(canvas.zoom, moreOrLessEquals(0.5));
      canvas
        ..lift()
        ..settle();
      expect(canvas.result, const Rect.fromLTWH(0, 50, 400, 300));
    });

    test('moving past the edge resists, and comes back to it', () {
      final canvas = _canvas()..pinch(2);
      final edge = canvas.result.left;
      canvas
        ..move(1, const Offset(100 + 260, 200))
        ..move(2, const Offset(300 + 260, 200));
      // 200 to the edge, and a third of the 60 past it.
      expect(edge, moreOrLessEquals(-200));
      expect(canvas.result.left, moreOrLessEquals(20));
      canvas
        ..lift()
        ..settle();
      expect(canvas.result.left, moreOrLessEquals(0));
    });

    test('one of them lifted: the other moves on without a jump', () {
      final canvas = _canvas()..pinch(2);
      final before = canvas.result;
      canvas.up(1);
      expect(canvas.result, rectMoreOrLessEquals(before));
      canvas.move(2, const Offset(310, 200));
      expect(
        canvas.result,
        rectMoreOrLessEquals(before.shift(const Offset(10, 0))),
      );
    });

    test('a third one changes nothing', () {
      final canvas = _canvas()..pinch(2);
      final before = canvas.view.value;
      canvas
        ..down(3, Offset.zero)
        ..move(3, const Offset(300, 300))
        ..up(3);
      expect(canvas.view.value, before);
    });

    test('nothing is taken while the picture comes back', () {
      final tool = FakeTool();
      final canvas = _canvas(tool: tool)
        ..pinch(5)
        ..lift();
      expect(canvas.needsFrames.value, isTrue);
      tool.log.clear();
      expect(canvas.pointerDown(const CanvasPointer(4, _center)), isFalse);
      expect(tool.log, isEmpty);
      canvas.settle();
      expect(canvas.pointerDown(const CanvasPointer(5, _center)), isTrue);
    });

    test('with less motion it is back at once', () {
      final canvas = _canvas()
        ..reducesMotion = true
        ..pinch(0.5)
        ..lift();
      expect(canvas.needsFrames.value, isFalse);
      expect(canvas.zoom, 1);
    });
  });

  group('one finger without a tool', () {
    test('is left to the host while the picture is whole', () {
      final canvas = _canvas();
      expect(canvas.pointerDown(const CanvasPointer(1, _center)), isFalse);
    });

    test('moves a zoomed picture', () {
      final canvas = _canvas()
        ..pinch(2)
        ..lift();
      expect(canvas.pointerDown(const CanvasPointer(1, _center)), isTrue);
      final before = canvas.result;
      canvas.move(1, _center + const Offset(-30, 20));
      expect(
        canvas.result,
        rectMoreOrLessEquals(before.shift(const Offset(-30, 20))),
      );
    });
  });

  group('the tool', () {
    test('gets every pointer first, and its moves and end', () {
      final tool = FakeTool();
      final canvas = _canvas(tool: tool);
      expect(tool.log, ['view']);
      canvas
        ..down(1, _center)
        ..move(1, _center)
        ..up(1);
      expect(tool.log, ['view', 'down 1', 'move 1', 'up 1']);
    });

    test('loses its finger to a second one it does not take', () {
      final tool = FakeTool();
      final canvas = _canvas(tool: tool);
      tool.log.clear();
      canvas.pinch(2);
      expect(tool.log.take(3), ['down 1', 'down 2 no', 'cancel 1']);
      expect(canvas.zoom, moreOrLessEquals(2));
      expect(tool.log.skip(3), everyElement('view'));
      expect(tool.view, canvas.view.value);

      // The finger left over draws nothing either.
      tool.log.clear();
      canvas
        ..up(1)
        ..move(2, _center)
        ..down(3, _center);
      expect(tool.log, everyElement('view'));
      canvas
        ..up(2)
        ..up(3)
        ..settle();
      tool.log.clear();
      canvas.down(4, _center);
      expect(tool.log, ['down 4']);
    });

    test('that takes both keeps them', () {
      final tool = FakeTool(takes: 2);
      final canvas = _canvas(tool: tool)..pinch(2);
      expect(canvas.zoom, 1);
      expect(tool.log, ['view', 'down 1', 'down 2', 'move 1', 'move 2']);
    });

    test('that places the picture is never zoomed over', () {
      final tool = FakeTool(placement: Float64List(16));
      final canvas = _canvas(tool: tool)
        ..pinch(2)
        ..scroll(_center, const Offset(0, -50));
      expect(tool.log, isNot(contains('cancel 1')));
      expect(canvas.zoom, 1);
      expect(canvas.startTransform(_center), isFalse);
    });

    test('a system cancel reaches it', () {
      final tool = FakeTool();
      _canvas(tool: tool)
        ..down(1, _center)
        ..pointerCancel(1);
      expect(tool.log.last, 'cancel 1');
    });

    test('that goes ends its gesture first, and the next gets the view', () {
      final first = FakeTool();
      final second = FakeTool();
      final canvas = _canvas(tool: first)..down(1, _center);
      first.log.clear();
      canvas.tool = second;
      expect(first.log, ['cancel 1', 'left']);
      expect(second.log, ['view']);
      canvas.move(1, Offset.zero);
      expect(second.log, ['view']);
    });

    test('runs the frames it needs', () {
      final tool = FakeTool();
      final canvas = _canvas(tool: tool);
      tool.log.clear();
      expect(canvas.needsFrames.value, isFalse);
      tool.needsFrames.value = true;
      expect(canvas.needsFrames.value, isTrue);
      canvas.advance(const Duration(milliseconds: 16));
      expect(tool.log, ['16 ms']);
      canvas.tool = null;
      expect(canvas.needsFrames.value, isFalse);
    });

    test('the middle button is the canvas\'s', () {
      final tool = FakeTool();
      final canvas = _canvas(tool: tool)
        ..scroll(_center, const Offset(0, -100));
      tool.log.clear();
      final before = canvas.result;
      expect(
        canvas.pointerDown(const CanvasPointer(1, _center), pans: true),
        isTrue,
      );
      canvas.move(1, _center + const Offset(5, 0));
      expect(tool.log, everyElement('view'));
      expect(canvas.result.left, moreOrLessEquals(before.left + 5));
    });
  });

  group('trackpad and scroll', () {
    test('a trackpad zooms and moves unless the tool takes it', () {
      final canvas = _canvas(tool: FakeTool());
      expect(canvas.startTransform(_center), isTrue);
      canvas.updateTransform(scale: 2, pan: const Offset(10, 0));
      expect(canvas.zoom, 2);
      expect(
        canvas.view.value!.toSource(const Offset(210, 200)),
        offsetMoreOrLessEquals(const Offset(400, 300)),
      );
      canvas.endTransform();

      final tool = FakeTool(takesTransform: true);
      final taken = _canvas(tool: tool)
        ..startTransform(_center)
        ..updateTransform(scale: 2)
        ..endTransform();
      expect(taken.zoom, 1);
      expect(tool.log, ['view', 'transform', 'transform end']);
    });

    test('a scroll up zooms in about the cursor, a step at most', () {
      final canvas = _canvas()
        ..scroll(const Offset(100, 200), const Offset(0, -500));
      expect(canvas.zoom, moreOrLessEquals(1.15));
      expect(
        canvas.view.value!.toSource(const Offset(100, 200)),
        offsetMoreOrLessEquals(const Offset(200, 300)),
      );
      canvas.scroll(const Offset(100, 200), const Offset(0, 500));
      expect(
        canvas.result,
        rectMoreOrLessEquals(const Rect.fromLTWH(0, 50, 400, 300)),
      );
      canvas.scroll(_center, const Offset(0, 500));
      expect(canvas.zoom, 1);
    });

    test('a scroll stops at the largest zoom', () {
      final canvas = _canvas();
      for (var i = 0; i < 50; i++) {
        canvas.scroll(_center, const Offset(0, -500));
      }
      expect(canvas.zoom, 3);
    });

    test('a scroll does not move the picture under a stroke', () {
      final canvas = _canvas(tool: FakeTool())
        ..down(1, _center)
        ..scroll(_center, const Offset(0, -500));
      expect(canvas.zoom, 1);
      canvas
        ..up(1)
        ..scroll(_center, const Offset(0, -500));
      expect(canvas.zoom, moreOrLessEquals(1.15));
    });

    test('a pinch that comes in shares is one gesture until it rests', () {
      final canvas = _canvas(tool: FakeTool());
      expect(canvas.scaleBy(const Offset(100, 200), 2), isTrue);
      expect(canvas.scaleBy(const Offset(100, 200), 2.5), isTrue);
      expect(canvas.zoom, greaterThan(3));
      expect(
        canvas.view.value!.toSource(const Offset(100, 200)),
        offsetMoreOrLessEquals(const Offset(200, 300)),
      );
      canvas.advance(const Duration(milliseconds: 100));
      expect(canvas.zoom, moreOrLessEquals(5));
      canvas.settle();
      expect(canvas.zoom, 3);
      expect(canvas.needsFrames.value, isFalse);
    });

    test('the tool may take it, and hears its end once', () {
      final tool = FakeTool(takesTransform: true);
      final canvas = _canvas(tool: tool)
        ..scaleBy(_center, 1.1)
        ..scaleBy(_center, 1.1)
        ..settle();
      expect(canvas.zoom, 1);
      expect(tool.log.where((line) => !line.endsWith('ms')), [
        'view',
        'transform',
        'transform end',
      ]);

      // A pointer ends it before it is told of itself.
      tool.log.clear();
      canvas
        ..scaleBy(_center, 1.1)
        ..down(1, _center);
      expect(tool.log, ['transform', 'transform end', 'down 1']);
      canvas.settle();
      expect(tool.log.last, 'down 1');
    });

    test('a pinch of no size, or under a stroke, is none', () {
      final canvas = _canvas(tool: FakeTool());
      for (final scale in [0.0, -1.0, double.nan, double.infinity]) {
        expect(canvas.scaleBy(_center, scale), isFalse);
      }
      canvas.down(1, _center);
      expect(canvas.scaleBy(_center, 2), isFalse);
      expect(canvas.zoom, 1);
    });

    test('the tool may take a scroll', () {
      final canvas = _canvas(tool: FakeTool(takesScroll: true))
        ..scroll(_center, const Offset(0, -500));
      expect(canvas.zoom, 1);
    });
  });

  test('resetZoom brings the picture back whole', () {
    final canvas = _canvas()
      ..pinch(2)
      ..lift()
      ..resetZoom();
    expect(canvas.zoom, moreOrLessEquals(2));
    canvas.settle();
    expect(canvas.zoom, 1);
  });

  test('another size or crop keeps the zoom and covers the area', () {
    final canvas = _canvas()
      ..pinch(2)
      ..lift()
      ..layout(const Size(800, 800));
    expect(canvas.zoom, moreOrLessEquals(2));
    expect(
      canvas.view.value!.toSource(const Offset(400, 400)),
      offsetMoreOrLessEquals(const Offset(400, 300)),
    );
    canvas.frame = EditFrame(
      _source,
      GeometryPart(center: SourcePoint(100, 100), size: SourceSize(200, 200)),
    );
    expect(canvas.result.left, lessThanOrEqualTo(0));
    expect(canvas.result.right, greaterThanOrEqualTo(800));
  });

  test('an edge stays at the edge when the canvas takes another shape', () {
    final canvas = _canvas()
      ..pinch(2)
      ..move(1, const Offset(100 + 200, 200))
      ..move(2, const Offset(300 + 200, 200))
      ..lift()
      ..settle();
    expect(canvas.result.left, moreOrLessEquals(0));
    // Wide: 800 x 600 at twice its fit has room on both sides.
    canvas.layout(const Size(1200, 300));
    expect(canvas.result.center.dx, moreOrLessEquals(600));
  });

  test('numbers that are none change nothing', () {
    final canvas = _canvas();
    expect(
      canvas.pointerDown(const CanvasPointer(1, Offset.infinite)),
      isFalse,
    );
    canvas
      ..startTransform(_center)
      ..updateTransform(scale: double.nan)
      ..updateTransform(scale: 0)
      ..updateTransform(pan: const Offset(double.infinity, 0))
      ..endTransform()
      ..scroll(_center, const Offset(0, double.nan));
    expect(canvas.result, const Rect.fromLTWH(0, 50, 400, 300));
  });

  test('the presets: how far each platform zooms', () {
    double maxZoom(EditPlatform platform) => EditCanvasPolicy.forEnvironment(
      EditEnvironment(
        platform: platform,
        width: EditWidthClass.narrow,
        input: EditInputClass.touch,
      ),
    ).maxZoom;
    expect(
      {for (final platform in EditPlatform.values) platform: maxZoom(platform)},
      {
        EditPlatform.android: 3,
        EditPlatform.iOS: 3,
        EditPlatform.macOS: 8,
        EditPlatform.desktop: 8,
        EditPlatform.web: 8,
      },
    );
  });
}

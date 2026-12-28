import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../../session/session_driver.dart';
import '../../shell/surface_driver.dart';

void main() {
  const size = Size(400, 400);

  // A surface whose colour tools are on the picture, their scene drawn alone.
  Future<(AdjustCanvas, Future<PixelImage> Function())> open(
    WidgetTester tester,
    EditTool tool,
  ) async {
    final driver = (await tester.runAsync(
      () => SurfaceDriver.open(
        brief: const EditBrief(
          tools: {...SessionDriver.photoTools, EditTool.blur, EditTool.curves},
        ),
      ),
    ))!;
    driver
      ..goInto(tool)
      ..surface.canvas!.layout(size);
    final painter = AdjustScenePainter(
      driver.surface.colours!,
      textStyle: const TextStyle(),
    );
    Future<PixelImage> draw() async => (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      painter.paint(Canvas(recorder), size);
      final image = recorder.endRecording().toImageSync(400, 400);
      try {
        return await PixelImage.read(image);
      } finally {
        image.dispose();
      }
    }))!;
    return (driver.surface.colours!, draw);
  }

  Color at(PixelImage image, Offset place) {
    final i = (place.dy.round() * image.size.width + place.dx.round()) * 4;
    final [r, g, b, a] = image.rgba.sublist(i, i + 4);
    return Color.fromARGB(a, r, g, b);
  }

  // A line need not run through the middle of the pixels.
  bool isMarked(PixelImage image, Offset place) => [
    for (final dx in [-0.5, 0.5])
      for (final dy in [-0.5, 0.5]) at(image, place + Offset(dx, dy)).a,
  ].any((alpha) => alpha > 0.5);

  // How many times a line that is walked along changes to the marks.
  int marksOf(PixelImage image, Iterable<Offset> way) {
    var (count, was) = (0, isMarked(image, way.last));
    for (final place in way) {
      final isMark = isMarked(image, place);
      if (isMark && !was) count++;
      was = isMark;
    }
    return count;
  }

  testWidgets('no blur draws nothing', (tester) async {
    final (tool, draw) = await open(tester, EditTool.blur);
    expect(tool.scene.value, isNull);
    expect((await draw()).rgba.every((value) => value == 0), isTrue);
  });

  testWidgets('a radial blur is two dashed circles and its middle', (
    tester,
  ) async {
    final (tool, draw) = await open(tester, EditTool.blur);
    tool.adjust.pickBlur(RegionalBlurShape.radial);
    final scene = tool.scene.value! as AdjustScene$Blur;
    final image = await draw();
    Iterable<Offset> circle(double radius) sync* {
      for (var i = 0; i < 1440; i++) {
        yield scene.center + Offset.fromDirection(i * 3.14159265 / 720, radius);
      }
    }

    expect(at(image, scene.center), const Color(0xFFFFFFFF));
    expect(marksOf(image, circle(scene.inner)), 22);
    if (scene.outer < 195) expect(marksOf(image, circle(scene.outer)), 64);
  });

  testWidgets('a linear blur is four dashed lines', (tester) async {
    final (tool, draw) = await open(tester, EditTool.blur);
    tool.adjust.pickBlur(RegionalBlurShape.linear);
    final scene = tool.scene.value! as AdjustScene$Blur;
    final image = await draw();
    final along = Offset(-scene.across.dy, scene.across.dx);
    Iterable<Offset> line(double from) sync* {
      for (var i = -150; i < 150; i++) {
        yield scene.center + scene.across * from + along * i.toDouble();
      }
    }

    for (final side in [-1.0, 1.0]) {
      expect(marksOf(image, line(scene.inner * side)), closeTo(300 / 18, 1));
      expect(marksOf(image, line(scene.outer * side)), closeTo(300 / 12, 1));
    }
  });

  testWidgets('the open curve is drawn in its colour', (tester) async {
    final (tool, draw) = await open(tester, EditTool.curves);
    tool.adjust.pickChannel(CurveChannel.green);
    final AdjustScene$Curves(:area) = tool.scene.value! as AdjustScene$Curves;
    Offset place(double x, double y) =>
        Offset(area.left + area.width * x, area.bottom - area.height * y);
    // Over the white line that changes nothing.
    final color = at(await draw(), place(0.5, 0.5));
    expect(color.g, greaterThan(color.r + 0.5));
    expect(color.g, greaterThan(color.b + 0.2));
  });
}

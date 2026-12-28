import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'crop_driver.dart';

const _touch = PointerDeviceKind.touch;
const _mouse = PointerDeviceKind.mouse;

CropController _browser({CropPolicy? policy}) => CropController(
  source: CropDriver.picture,
  policy: policy,
  environment: const EditEnvironment(
    platform: EditPlatform.web,
    width: EditWidthClass.wide,
    input: EditInputClass.pointer,
  ),
)..layout(CropDriver.area);

double _handleSide(CropController crop) =>
    crop.scene.value!.handles[CropHandle.topLeft]!.width;

void main() {
  group('as a tool of the canvas', () {
    test('it puts the picture where its scene does, once it has a view', () {
      final crop = CropController(source: CropDriver.picture);
      final CanvasTool tool = crop;
      expect(tool.placement!.value, isNull);

      tool.viewChanged(
        CanvasView(
          size: const Size(400, 600),
          area: CropDriver.area,
          result: CropDriver.area,
          matrix: Float64List(16),
        ),
      );
      expect(tool.placement!.value, crop.scene.value!.matrix);

      tool.viewChanged(null);
      expect(tool.placement!.value, isNull);
    });

    test('the grid alone does not move the picture', () {
      final driver = CropDriver(CropPolicy.$Android)
        ..drag(const Offset(200, 200), const Offset(1, 0));
      var moves = 0;
      driver.wheel(5);
      driver.settle();
      driver.crop.placement.addListener(() => moves++);
      driver.pass(500);
      expect(moves, 0);
    });

    test('a pointer taken away ends as one that went up', () {
      final driver = CropDriver(CropPolicy.$Desktop, geometry: CropDriver.half)
        ..drag(const Offset(200, 200), const Offset(20, 0));
      final part = driver.part;
      driver.crop.pointerCancel(1);
      expect(driver.phase, const CropPhase$Idle());
      expect(driver.part, part);
      expect(driver.steps, 1);
    });

    test('the right button is not taken', () {
      final driver = CropDriver(CropPolicy.$Android);
      expect(
        driver.crop.pointerDown(
          const CanvasPointer(1, Offset(200, 200), isSecondary: true),
        ),
        isFalse,
      );
    });
  });

  group('the cursor', () {
    // The frame is 200 x 150 about (200, 200).
    const places = {
      'a corner': (Offset(100, 125), SystemMouseCursors.resizeUpLeftDownRight),
      'the other corner': (
        Offset(300, 125),
        SystemMouseCursors.resizeUpRightDownLeft,
      ),
      'the top': (Offset(200, 125), SystemMouseCursors.resizeUpDown),
      'the left': (Offset(100, 200), SystemMouseCursors.resizeLeftRight),
      'the inside': (Offset(200, 200), SystemMouseCursors.move),
      'the outside': (Offset(20, 20), MouseCursor.defer),
    };
    for (final MapEntry(key: name, value: (place, cursor)) in places.entries) {
      test('over $name', () {
        final driver = CropDriver(
          CropPolicy.$Desktop,
          geometry: CropDriver.half,
        );
        expect(
          driver.crop.hover(CanvasPointer(1, place, kind: _mouse)),
          cursor,
        );
        expect(driver.crop.hover(null), MouseCursor.defer);
      });
    }
  });

  group('the preset follows what the user points with', () {
    test('a finger in a browser gets larger handles, a mouse small ones', () {
      final crop = _browser();
      expect(_handleSide(crop), 10);

      crop.pointerDown(const CanvasPointer(1, Offset(200, 200), kind: _touch));
      expect(_handleSide(crop), 24);
      crop.pointerCancel(1);

      crop.hover(const CanvasPointer(2, Offset(200, 200), kind: _mouse));
      expect(_handleSide(crop), 10);
    });

    test('not in the middle of a gesture', () {
      final crop = _browser()
        ..pointerDown(const CanvasPointer(1, Offset(200, 200), kind: _touch))
        ..hover(const CanvasPointer(2, Offset(10, 10), kind: _mouse));
      expect(_handleSide(crop), 24);
    });

    test('a policy the host gave stays', () {
      const finger = CanvasPointer(1, Offset(200, 200));
      final given = _browser(policy: CropPolicy.$Web)..pointerDown(finger);
      expect(_handleSide(given), 10);

      final set = _browser()
        ..policy = CropPolicy.$Web
        ..pointerDown(finger);
      expect(_handleSide(set), 10);
    });
  });
}

import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';

void main() {
  // A 200 x 100 picture turned a quarter clockwise and shown twice as large,
  // its corner at (250, 30): right becomes down, down becomes left.
  final view = CanvasView(
    size: const Size(400, 500),
    area: const Rect.fromLTWH(0, 0, 400, 460),
    result: const Rect.fromLTWH(50, 30, 200, 400),
    matrix: Float64List.fromList([
      ...[0, 2, 0, 0],
      ...[-2, 0, 0, 0],
      ...[0, 0, 1, 0],
      ...[250, 30, 0, 1],
    ]),
    zoom: 1.5,
  );

  test('a place in the picture has its place on the canvas, and back', () {
    final places = {
      Offset.zero: const Offset(250, 30),
      const Offset(200, 0): const Offset(250, 430),
      const Offset(0, 100): const Offset(50, 30),
      const Offset(100, 50): const Offset(150, 230),
    };
    for (final MapEntry(key: source, value: canvas) in places.entries) {
      expect(view.toCanvas(source), canvas);
      expect(view.toSource(canvas), source);
    }
  });

  test('the scale is of one source pixel, however it is turned', () {
    expect(view.scale, 2);
  });
}

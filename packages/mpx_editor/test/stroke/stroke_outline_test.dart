import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

/// What a filled outline covers, on a 200 x 200 ground.
final class _Ground {
  _Ground._(this._rgba);

  static const side = 200;

  static Future<_Ground> of(StrokePath path, double width) async {
    final recorder = ui.PictureRecorder();
    // See-through, so that a piece drawn twice would show.
    ui.Canvas(recorder).drawPath(
      (StrokeOutlineBuilder()..addStroke(path, width)).build(),
      ui.Paint()
        // Whether a pixel's middle is inside, and nothing in between.
        ..isAntiAlias = false
        ..color = const ui.Color(0x80FFFFFF),
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(side, side);
    final data = await image.toByteData();
    picture.dispose();
    image.dispose();
    return _Ground._(data!.buffer.asUint8List());
  }

  final Uint8List _rgba;

  int at(int x, int y) => _rgba[(y * side + x) * 4 + 3];

  /// The pixels wholly within [radius] of [center] that are not covered once.
  int holes(ui.Offset center, double radius) {
    var count = 0;
    for (var y = 0; y < side; y++) {
      for (var x = 0; x < side; x++) {
        final far =
            (ui.Offset(x + 0.5, y + 0.5) - center).distance > radius - 1;
        if (!far && at(x, y) != 128) count++;
      }
    }
    return count;
  }

  /// The covered pixels further than [radius] from every one of [centers].
  int spill(List<ui.Offset> centers, double radius) {
    var count = 0;
    for (var y = 0; y < side; y++) {
      for (var x = 0; x < side; x++) {
        if (at(x, y) == 0) continue;
        final place = ui.Offset(x + 0.5, y + 0.5);
        if (centers.every((c) => (place - c).distance > radius + 1)) count++;
      }
    }
    return count;
  }
}

StrokePath _path(List<(double, double)> points) =>
    StrokePath([for (final (x, y) in points) StrokePoint(x, y)]);

void main() {
  test('one point is a disc', () async {
    final ground = await _Ground.of(_path([(100, 100)]), 40);

    expect(ground.holes(const ui.Offset(100, 100), 20), 0);
    expect(ground.spill([const ui.Offset(100, 100)], 20), 0);
  });

  test('a straight line is a capsule', () async {
    final ground = await _Ground.of(
      _path([(40, 100), (100, 100), (160, 100)]),
      30,
    );

    final along = [for (var x = 40.0; x <= 160; x++) ui.Offset(x, 100)];
    for (final place in along) {
      expect(ground.holes(place, 15), 0, reason: '$place');
    }
    expect(ground.spill(along, 15), 0);
  });

  test('no hole where a stroke meets its own cap, crosses itself or turns '
      'back', () async {
    final strokes = {
      'back on itself': [(40, 100), (150, 100), (60, 102)],
      'a loop': [
        for (var i = 0; i <= 40; i++)
          (
            100 + 50 * math.cos(i * math.pi / 16),
            100 + 50 * math.sin(i * math.pi / 16),
          ),
      ],
      'an eight': [
        for (var i = 0; i <= 48; i++)
          (
            100 + 60 * math.sin(i * math.pi / 24),
            100 + 50 * math.sin(i * math.pi / 12),
          ),
      ],
      'a zigzag': [
        for (var i = 0; i < 12; i++) (i.isEven ? 60 : 140, 60 + i * 7),
      ],
      'a curl tighter than its width': [
        for (var i = 0; i <= 30; i++)
          (100 + 6 * math.cos(i / 3), 100 + 6 * math.sin(i / 3)),
      ],
    };
    for (final MapEntry(key: name, value: points) in strokes.entries) {
      final path = StrokePath([
        for (final (x, y) in points) StrokePoint(x.toDouble(), y.toDouble()),
      ]);
      final ground = await _Ground.of(path, 30);
      // The smoothed line passes through the ends and through the middle
      // between any two points, whatever it does in between.
      final places = [
        ui.Offset(path.points.first.x, path.points.first.y),
        for (var i = 1; i < path.points.length; i++)
          ui.Offset(
            (path.points[i - 1].x + path.points[i].x) / 2,
            (path.points[i - 1].y + path.points[i].y) / 2,
          ),
        ui.Offset(path.points.last.x, path.points.last.y),
      ];
      for (final place in places) {
        expect(ground.holes(place, 15), 0, reason: '$name at $place');
      }
    }
  });

  test('no hole in two hundred random scribbles', () async {
    final random = math.Random(5);
    for (var round = 0; round < 200; round++) {
      final width = 6 + random.nextDouble() * 50;
      final path = StrokePath([
        for (var i = 0; i < 12; i++)
          StrokePoint(
            30 + random.nextDouble() * 140,
            30 + random.nextDouble() * 140,
          ),
      ]);
      final ground = await _Ground.of(path, width);
      for (var i = 1; i < path.points.length; i++) {
        final place = ui.Offset(
          (path.points[i - 1].x + path.points[i].x) / 2,
          (path.points[i - 1].y + path.points[i].y) / 2,
        );
        expect(ground.holes(place, width / 2), 0, reason: 'round $round');
      }
    }
  });

  test('the width follows the points\' factors', () async {
    final ground = await _Ground.of(
      StrokePath([
        StrokePoint(40, 100, width: 0.5),
        StrokePoint(100, 100, width: 0.5),
        StrokePoint(160, 100),
      ]),
      40,
    );

    expect(ground.at(40, 92), 128);
    expect(ground.at(40, 88), 0);
    expect(ground.at(160, 82), 128);
    expect(ground.at(160, 78), 0);
  });

  test('a stroke pressed to nothing draws nothing and does not fail', () async {
    final ground = await _Ground.of(
      StrokePath([
        StrokePoint(40, 100, width: 0),
        StrokePoint(100, 100, width: 0),
        StrokePoint(100, 100, width: 0),
      ]),
      40,
    );

    expect(ground.spill(const [], 0), 0);
  });
}

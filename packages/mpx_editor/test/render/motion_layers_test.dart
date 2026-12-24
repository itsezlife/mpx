import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/motion/motion_layers.dart';

/// Entities of 20 x 20, the lowest first. A letter in upper case moves; the
/// number is its middle.
MotionLayers _layers(List<(String, double)> entities) => MotionLayers.of(
  [
    for (final (id, x) in entities)
      EditEntity$Host(
        id: EntityId(id),
        placement: EntityPlacement(center: SourcePoint(x, 0)),
        content: const HostContentKey('any'),
        hint: HostContentHint.sticker,
        baseSize: SourceSize(20, 20),
        animated: id == id.toUpperCase(),
      ),
  ],
  moving: {
    for (final (id, _) in entities)
      if (id == id.toUpperCase()) EntityId(id),
  },
  sizeOf: (_) => const ui.Size(20, 20),
);

String _ids(List<EditEntity> entities) =>
    entities.map((entity) => entity.id.value).join();

void main() {
  for (final (name, entities, below, moving, above, keeps) in [
    ('only what moves', [('A', 0.0), ('B', 5.0)], '', 'AB', '', true),
    ('a still below', [('a', 0.0), ('B', 5.0)], 'a', 'B', '', true),
    ('a still above', [('A', 0.0), ('b', 5.0)], '', 'A', 'b', true),
    (
      'below and above',
      [('a', 0.0), ('B', 5.0), ('c', 5.0)],
      'a',
      'B',
      'c',
      true,
    ),
    (
      'a still over it that does not touch it stays below',
      [('A', 0.0), ('b', 50.0)],
      'b',
      'A',
      '',
      true,
    ),
    (
      'one between two that touches neither',
      [('A', 0.0), ('b', 100.0), ('C', 0.0)],
      'b',
      'AC',
      '',
      true,
    ),
    (
      'one between two, over the lower only',
      [('A', 0.0), ('b', 15.0), ('C', 100.0)],
      '',
      'AC',
      'b',
      true,
    ),
    (
      'one between two, under the upper only',
      [('A', 0.0), ('b', 85.0), ('C', 100.0)],
      'b',
      'AC',
      '',
      true,
    ),
    (
      'one between two that touches both',
      [('A', 0.0), ('b', 5.0), ('C', 10.0)],
      'b',
      'AC',
      '',
      false,
    ),
    (
      'the fewest are turned around',
      [('A', 0.0), ('b', 5.0), ('c', 5.0), ('D', 10.0), ('e', 10.0)],
      'bc',
      'AD',
      'e',
      false,
    ),
  ]) {
    test(name, () {
      final layers = _layers(entities);
      expect(
        (_ids(layers.below), _ids(layers.moving), _ids(layers.above)),
        (below, moving, above),
      );
      expect(layers.keepsOrder, keeps);
    });
  }

  test('boxes meet by what they cover, turned as they are', () {
    TurnedBox box(double x, double y, double degrees) => TurnedBox(
      center: ui.Offset(x, y),
      size: const ui.Size(100, 10),
      angle: degrees * 3.141592653589793 / 180,
    );
    expect(box(0, 0, 0).overlaps(box(0, 11, 0)), isFalse);
    expect(box(0, 0, 0).overlaps(box(0, 10, 0)), isFalse);
    expect(box(0, 0, 0).overlaps(box(0, 9, 0)), isTrue);
    expect(box(0, 0, 0).overlaps(box(0, 40, 90)), isTrue);
    expect(box(0, 0, 0).overlaps(box(60, 60, 90)), isFalse);
    // Side by side along a diagonal: their upright bounds overlap.
    expect(box(0, 0, 45).overlaps(box(20, 0, 45)), isFalse);
    expect(box(0, 0, 45).overlaps(box(10, 10, 45)), isTrue);
  });
}

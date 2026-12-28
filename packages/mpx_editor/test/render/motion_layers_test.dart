import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/motion/motion_layers.dart';

TurnedBox _box(double x, [double width = 20]) =>
    TurnedBox(center: ui.Offset(x, 0), size: ui.Size(width, 20), angle: 0);

/// Entities of 20 x 20, the lowest first; the number is their middle. A letter
/// in upper case moves. `t` and `f` are texts 60 wide with an emoji of 20 at
/// their right end that moves, `f` with a frame.
MotionLayers _layers(List<(String, double)> entities) => MotionLayers.of([
  for (final (id, x) in entities)
    (
      entity: EditEntity$Host(
        id: EntityId(id),
        placement: EntityPlacement(center: SourcePoint(x, 0)),
        content: HostContentKey(id),
        hint: HostContentHint.sticker,
        baseSize: SourceSize(20, 20),
        animated: false,
      ),
      still: switch (id) {
        't' || 'f' => _box(x, 60),
        _ when id == id.toUpperCase() => null,
        _ => _box(x),
      },
      moving: [
        if ('tf'.contains(id) || id == id.toUpperCase())
          MovingPlace(
            content: HostContentKey(id),
            center: SourcePoint('tf'.contains(id) ? x + 20 : x, 0),
            box: const ui.Size(20, 20),
            angle: EditAngle.zero,
            mirrored: false,
          ),
      ],
      hides: id == 'f',
    ),
]);

String _ids(List<EditEntity> entities) =>
    entities.map((entity) => entity.id.value).join();

String _contents(List<MovingPlace> places) =>
    places.map((place) => place.content.value).join();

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
    // Letters are a still, and their own emoji lie over it.
    ('a text alone', [('t', 0.0)], 't', 't', '', true),
    ('a text over what moves', [('A', 0.0), ('t', 0.0)], '', 'At', 't', true),
    ('a text under what moves', [('t', 0.0), ('A', 0.0)], 't', 'tA', '', true),
    (
      'a still over a text\'s emoji',
      [('t', 0.0), ('a', 20.0)],
      't',
      't',
      'a',
      true,
    ),
    (
      'a still over its letters only',
      [('t', 0.0), ('a', -20.0)],
      'ta',
      't',
      '',
      true,
    ),
    (
      'a text over another\'s emoji',
      [('t', 0.0), ('t', 0.0)],
      't',
      'tt',
      't',
      true,
    ),
    // A frame above all that moves would hide its own emoji.
    ('a framed text', [('f', 0.0)], 'f', 'f', '', true),
    (
      'a framed text over what moves',
      [('A', 0.0), ('f', 0.0)],
      'f',
      'Af',
      '',
      false,
    ),
    (
      'a framed text beside what moves',
      [('A', 90.0), ('f', 0.0)],
      'f',
      'Af',
      '',
      true,
    ),
    (
      'a still over a framed text\'s emoji',
      [('f', 0.0), ('a', 20.0)],
      'f',
      'f',
      'a',
      true,
    ),
  ]) {
    test(name, () {
      final layers = _layers(entities);
      expect(
        (_ids(layers.below), _contents(layers.moving), _ids(layers.above)),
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

import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'geometry_cases.dart';
import 'render_fixtures.dart';

void main() {
  const source = RenderFixtures.size;

  group('a point goes to the result and back', () {
    for (final entry in geometryCases) {
      test(entry.name, () {
        final frame = EditFrame(source, entry.geometry);

        final inside = frame.toResult(const Offset(17, 23));

        expect(
          (frame.toSource(inside) - const Offset(17, 23)).distance,
          closeTo(0, 1e-9),
        );
        expect(
          frame.size,
          Size(entry.size.width.toDouble(), entry.size.height.toDouble()),
        );
      });
    }
  });

  test('a turned picture\'s corner is where the turn puts it', () {
    final frame = EditFrame(
      source,
      GeometryPart.full(source).copyWith(quarterTurns: 1),
    );

    expect(frame.toResult(Offset.zero), const Offset(60, 0));
    expect(frame.toSource(const Offset(60, 80)), const Offset(80, 0));
  });

  test('the still\'s size: within the side, scaled up only when asked', () {
    final frame = EditFrame(const MediaDimensions(4000, 3000), null);

    expect(
      frame.pixelsFor(const OutputSpec()),
      const MediaDimensions(2560, 1920),
    );
    expect(
      EditFrame(source, null).pixelsFor(const OutputSpec()),
      const MediaDimensions(80, 60),
    );
    expect(
      EditFrame(
        source,
        null,
      ).pixelsFor(const OutputSpec(maxSide: 512, upscale: true)),
      const MediaDimensions(512, 384),
    );
    expect(
      EditFrame(
        const MediaDimensions(9000, 2),
        null,
      ).pixelsFor(const OutputSpec(maxSide: 1000)),
      const MediaDimensions(1000, 1),
    );
  });
}

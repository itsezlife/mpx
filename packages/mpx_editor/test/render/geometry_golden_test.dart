import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

import '../golden_baseline.dart';
import 'geometry_cases.dart';
import 'render_fixtures.dart';

/// The picture of each geometry as a whole, edges and corners included. The
/// flat areas are held in `edit_render_test.dart`, on every host.
void main() {
  useGoldenBaselines('test/render/geometry_golden_test.dart');

  for (final entry in geometryCases) {
    test('geometry ${entry.name}', () async {
      await RenderGoldens.expectMatch(
        await RenderFixtures.still(
          RenderFixtures.recipe(geometry: entry.geometry),
          output: const OutputSpec(maxSide: 160, upscale: true),
        ),
        'geometry_${entry.name}',
      );
    });
  }

  for (final (name, clip) in const [
    ('ellipse', OutputClip.ellipse()),
    ('rounded', OutputClip.roundedRect(1 / 8)),
  ]) {
    test('clip $name', () async {
      await RenderGoldens.expectMatch(
        await RenderFixtures.still(
          RenderFixtures.recipe(
            geometry: GeometryPart(
              center: SourcePoint(40, 30),
              size: SourceSize(40, 40),
              angle: EditAngle.degrees(20),
            ),
          ),
          output: OutputSpec(
            maxSide: 160,
            upscale: true,
            format: StillFormat.png,
            alpha: true,
            clip: clip,
          ),
        ),
        'clip_$name',
      );
    });
  }
}

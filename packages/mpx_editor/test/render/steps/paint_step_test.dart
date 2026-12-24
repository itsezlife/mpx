import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

import '../render_fixtures.dart';

void main() {
  test('not built yet: the edit is refused, not lost', () async {
    await UnbuiltEdit.expectRefused(
      RenderFixtures.recipe(
        paint: PaintPart([
          PaintItem.arrow(
            tail: SourcePoint(4, 4),
            tip: SourcePoint(40, 40),
            headLength: 8,
            color: const EditColor(0xFFFFFFFF),
            thickness: 4,
          ),
        ]),
      ),
    );
  });
}

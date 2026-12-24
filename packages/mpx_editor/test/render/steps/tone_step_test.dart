import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

import '../render_fixtures.dart';

void main() {
  test('not built yet: the edit is refused, not lost', () async {
    await UnbuiltEdit.expectRefused(
      RenderFixtures.recipe(
        adjust: AdjustPart(values: const {AdjustTool.contrast: 0.5}),
      ),
    );
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

import '../render_fixtures.dart';

void main() {
  test('not built yet: the edit is refused, not lost', () async {
    await UnbuiltEdit.expectRefused(
      RenderFixtures.recipe(
        entities: EntitiesPart([
          EditEntity$Photo(
            id: const EntityId('1'),
            placement: EntityPlacement(center: SourcePoint(40, 30)),
            asset: RecipeAssetId('photo.jpg'),
            baseSize: SourceSize(20, 20),
          ),
        ]),
      ),
    );
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import 'exif_picture.dart';
import 'render_fixtures.dart';

Matcher _failsWith(String code) => throwsA(
  isA<EditRenderFailed>().having((error) => error.code, 'code', code),
);

void main() {
  test('assets come from the files of a directory', () async {
    final directory = Directory.systemTemp.createTempSync('mpx_editor_');
    addTearDown(() => directory.deleteSync(recursive: true));
    File('${directory.path}/a.jpg').writeAsBytesSync(sidewaysJpeg);
    final content = RenderContent.directory(directory.path);

    final whole = await content.loadAsset(RecipeAssetId('a.jpg'));
    addTearDown(whole.dispose);
    final reduced = await content.loadAsset(
      RecipeAssetId('a.jpg'),
      maxSide: 16,
    );
    addTearDown(reduced.dispose);

    expect((whole.width, whole.height), (32, 64));
    expect((reduced.width, reduced.height), (8, 16));
    await expectLater(
      content.loadAsset(RecipeAssetId('b.jpg')),
      _failsWith(EditRenderFailed.missingAsset),
    );
    await expectLater(
      const RenderContent().loadAsset(RecipeAssetId('a.jpg')),
      _failsWith(EditRenderFailed.missingAsset),
    );
  });

  test('host content comes by its key; without a picture it fails', () async {
    final asked = <(String, int)>[];
    final content = RenderContent(
      entityPicture: (key, maxSide) async {
        asked.add((key.value, maxSide));
        if (key.value == 'broken') throw StateError('the host\'s');
        return key.value == 'here'
            ? HostPicture.still(RenderFixtures.quarters())
            : null;
      },
    );

    final picture = await content.loadEntity(const HostContentKey('here'), 512);
    addTearDown(picture.dispose);

    expect(asked, [('here', 512)]);
    for (final key in ['gone', 'broken']) {
      await expectLater(
        content.loadEntity(HostContentKey(key), 512),
        _failsWith(EditRenderFailed.missingContent),
      );
    }
    await expectLater(
      const RenderContent().loadEntity(const HostContentKey('here'), 512),
      _failsWith(EditRenderFailed.missingContent),
    );
  });

  test('something still of what moves is its first frame', () async {
    final moving = FakeMovingContent();
    final content = RenderContent(
      entityPicture: (key, maxSide) async => moving.picture(),
    );
    const key = HostContentKey('here');

    (await content.loadEntityStill(key, 300)).dispose();
    expect(moving.asked, [(Duration.zero, 300)]);
    expect(moving.open, 0);

    moving.failure = StateError('no frame');
    await expectLater(
      content.loadEntityStill(key, 300),
      _failsWith(EditRenderFailed.missingContent),
    );
    expect(moving.open, 0);
  });
}

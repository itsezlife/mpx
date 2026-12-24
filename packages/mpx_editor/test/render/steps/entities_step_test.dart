import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../../golden_baseline.dart';
import '../render_fixtures.dart';

/// A picture of [size]: white, its right half black.
ui.Image _picture([MediaDimensions size = const MediaDimensions(20, 20)]) =>
    RenderFixtures.draw(size, (canvas) {
      void half(double x, ui.Color color) => canvas.drawRect(
        ui.Rect.fromLTWH(x, 0, size.width / 2, size.height.toDouble()),
        ui.Paint()
          ..isAntiAlias = false
          ..color = color,
      );
      half(0, const ui.Color(0xFFFFFFFF));
      half(size.width / 2, const ui.Color(0xFF000000));
    });

EditEntity$Host _host({
  String id = '1',
  String content = 'sticker',
  double x = 40,
  double y = 30,
  double scale = 1,
  double degrees = 0,
  bool mirrored = false,
  bool animated = false,
  SourceSize? size,
}) => EditEntity$Host(
  id: EntityId(id),
  placement: EntityPlacement(
    center: SourcePoint(x, y),
    scale: scale,
    angle: EditAngle.degrees(degrees),
    mirrored: mirrored,
  ),
  content: HostContentKey(content),
  hint: HostContentHint.sticker,
  baseSize: size ?? SourceSize(20, 20),
  animated: animated,
);

EditEntity$Text _text(String says, {List<InlinePicture> pictures = const []}) =>
    EditEntity$Text(
      id: const EntityId('text'),
      placement: EntityPlacement(center: SourcePoint(40, 30)),
      text: says,
      style: EntityTextStyle.plain,
      color: const EditColor(0xFFFFFFFF),
      typeface: const TypefaceKey('default'),
      align: EntityTextAlign.center,
      size: 0.5,
      maxWidth: 76,
      pictures: pictures,
    );

InlinePicture _inline(String key) =>
    InlinePicture(start: 0, end: 1, content: HostContentKey(key));

/// A host that has [_picture] for everything but `gone`, and remembers what
/// it was asked for.
final class _Host {
  final List<(String, int)> asked = [];

  RenderContent get content => RenderContent(
    asset: (id) {
      asked.add((id.value, 0));
      return EditSource.image(_picture());
    },
    entityPicture: (key, maxSide) async {
      asked.add((key.value, maxSide));
      return key.value == 'gone' ? null : HostPicture.still(_picture());
    },
  );
}

Future<PixelImage> _still(List<EditEntity> entities, {_Host? host}) =>
    RenderFixtures.still(
      RenderFixtures.recipe(entities: EntitiesPart(entities)),
      content: (host ?? _Host()).content,
    );

String _isBlackAt(PixelImage image, int x, int y) => switch (image.at(x, y)) {
  [0, 0, 0, 255] => '#',
  _ => image.letterAt(x, y),
};

/// The left, the right, the top and the bottom of a 20 x 20 entity at the
/// picture's middle, a little off its axes.
String _around(PixelImage image) => [
  _isBlackAt(image, 34, 31),
  _isBlackAt(image, 45, 31),
  _isBlackAt(image, 41, 24),
  _isBlackAt(image, 41, 35),
].join();

void main() {
  test('host content stands at its place, over what is below', () async {
    final image = await _still([_host()]);
    expect(_around(image), 'W###');
    expect(image.quarters, 'RG/BY');
    expect(image.letterAt(28, 31), 'B');
    expect(image.letterAt(52, 31), 'Y');
  });

  test('is mirrored, scaled and then turned', () async {
    expect(_around(await _still([_host(mirrored: true)])), '#WWW');
    // Clockwise: the black right half goes to the bottom.
    expect(_around(await _still([_host(degrees: 90)])), '##W#');
    expect(_around(await _still([_host(degrees: 90, mirrored: true)])), 'WW#W');
    final large = await _still([_host(scale: 2)]);
    expect(large.letterAt(22, 31), 'W');
    expect(_isBlackAt(large, 57, 31), '#');
  });

  test('keeps its shape in a box of another', () async {
    final image = await _still([_host(size: SourceSize(20, 40))]);
    expect(image.letterAt(35, 25), 'W');
    expect(image.letterAt(35, 15), 'R');
  });

  test('the last one is in front', () async {
    final right = _host(id: '2', x: 50);
    expect((await _still([_host(), right])).letterAt(45, 31), 'W');
    expect(_isBlackAt(await _still([right, _host()]), 45, 31), '#');
  });

  test('a photo is read from its file', () async {
    final host = _Host();
    final image = await _still([
      EditEntity$Photo(
        id: const EntityId('1'),
        placement: EntityPlacement(center: SourcePoint(40, 30)),
        asset: RecipeAssetId('photo.jpg'),
        baseSize: SourceSize(20, 20),
      ),
    ], host: host);
    expect(_around(image), 'W###');
    expect(host.asked, [('photo.jpg', 0)]);
  });

  test('content that moves is the picture the host gives for it', () async {
    expect(_around(await _still([_host(animated: true)])), 'W###');
  });

  test('a text is drawn in its colour, mid at its place', () async {
    // The test font's letters are full squares of the font size, 40 here.
    final image = await _still([_text('X')]);
    expect(image.letterAt(40, 30), 'W');
    expect(image.letterAt(24, 30), 'W');
    expect(image.letterAt(55, 30), 'W');
    expect(image.letterAt(17, 30), 'B');
    expect(image.letterAt(63, 30), 'Y');
  });

  test('a text breaks its lines at its own width at every size', () async {
    // Two letters are 80 wide, the most is 76.
    final whole = await _still([_text('XX')]);
    expect(whole.letterAt(10, 30), 'B');
    expect(whole.letterAt(40, 2), 'W');
    final half = await RenderFixtures.still(
      RenderFixtures.recipe(entities: EntitiesPart([_text('XX')])),
      output: const OutputSpec(maxSide: 40),
    );
    expect(half.letterAt(5, 15), 'B');
    expect(half.letterAt(20, 1), 'W');
  });

  test('is cropped, turned and mirrored with the picture', () async {
    final image = await RenderFixtures.still(
      RenderFixtures.recipe(
        geometry: GeometryPart(
          center: SourcePoint(40, 30),
          size: SourceSize(40, 40),
          mirrored: true,
        ),
        entities: EntitiesPart([_host()]),
      ),
      content: _Host().content,
    );
    expect(image.size, const MediaDimensions(40, 40));
    expect(_isBlackAt(image, 14, 21), '#');
    expect(image.letterAt(25, 21), 'W');
  });

  group('what is missing fails the render', () {
    Future<void> expectFailed(EditEntity entity, String code) => expectLater(
      RenderFixtures.still(
        RenderFixtures.recipe(entities: EntitiesPart([entity])),
        content: entity is EditEntity$Host
            ? _Host().content
            : const RenderContent(),
      ),
      throwsA(
        isA<EditRenderFailed>().having((error) => error.code, 'code', code),
      ),
    );

    test('a picture the host does not have', () async {
      await expectFailed(
        _host(content: 'gone'),
        EditRenderFailed.missingContent,
      );
    });

    test('the file of a photo', () async {
      await expectFailed(
        EditEntity$Photo(
          id: const EntityId('1'),
          placement: EntityPlacement(center: SourcePoint(40, 30)),
          asset: RecipeAssetId('photo.jpg'),
          baseSize: SourceSize(20, 20),
        ),
        EditRenderFailed.missingAsset,
      );
    });

    test('a picture inside a text', () async {
      await expectLater(
        _still([
          _text('X', pictures: [_inline('gone')]),
        ]),
        throwsA(
          isA<EditRenderFailed>().having(
            (error) => error.code,
            'code',
            EditRenderFailed.missingContent,
          ),
        ),
      );
    });
  });

  test('a picture inside a text is drawn in its place', () async {
    // 48 wide: the font's size and a fifth, white and then black.
    final image = await _still([
      _text('X', pictures: [_inline('smile')]),
    ]);
    expect(image.letterAt(20, 30), 'W');
    expect(_isBlackAt(image, 60, 30), '#');
    expect(image.letterAt(10, 32), 'B');
  });

  test('a picture is asked for once, whatever the entities do', () async {
    final host = _Host();
    final image = RenderFixtures.quarters();
    addTearDown(image.dispose);
    final preview = await EditPreview.load(
      EditSource.image(image),
      maxSide: 80,
      content: host.content,
    );
    addTearDown(preview.dispose);
    void show(List<EditEntity> entities) => preview.recipe =
        RenderFixtures.recipe(entities: EntitiesPart(entities));

    show([_host(), _host(id: '2', x: 20)]);
    expect(preview.isSettled, isFalse);
    while (!preview.isSettled) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(host.asked, [('sticker', 80)]);

    // From here on nothing waits: a drag is on screen in the same frame.
    show([_host(scale: 30)]);
    expect(preview.isSettled, isTrue);
    show([]);
    show([_host()]);
    expect(preview.isSettled, isTrue);
    expect(_around(await RenderFixtures.shown(preview)), 'W###');
    expect(host.asked, hasLength(1));
  });

  group('golden', () {
    useGoldenBaselines('test/render/steps/entities_step_test.dart');

    test('entities', () async {
      await RenderGoldens.expectMatch(
        await _still([
          _text('X'),
          _host(x: 20, y: 20, degrees: 30),
          _host(id: '2', x: 60, y: 40, scale: 1.5, mirrored: true),
        ]),
        'entities',
      );
    });
  });
}

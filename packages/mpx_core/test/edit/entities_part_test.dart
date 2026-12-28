import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

EntityPlacement _at(double x, double y) =>
    EntityPlacement(center: SourcePoint(x, y));

EditEntity$Text _text(
  String id,
  String text, {
  List<InlinePicture> pictures = const [],
}) => EditEntity$Text(
  id: EntityId(id),
  placement: _at(100, 100),
  text: text,
  pictures: pictures,
  style: EntityTextStyle.filled,
  color: const EditColor(0xFFFFFFFF),
  typeface: const TypefaceKey('serif'),
  align: EntityTextAlign.center,
  size: 1 / 9,
  maxWidth: 980,
);

EditEntity _sticker(String id, String key) => EditEntity.host(
  id: EntityId(id),
  placement: _at(10, 10),
  content: HostContentKey(key),
  hint: HostContentHint.sticker,
  baseSize: SourceSize(512, 512),
  animated: true,
);

EditEntity _photo(String id, String asset) => EditEntity.photo(
  id: EntityId(id),
  placement: _at(10, 10),
  asset: RecipeAssetId(asset),
  baseSize: SourceSize(640, 480),
);

void main() {
  test('the order is the draw order', () {
    final part = EntitiesPart([_sticker('a', 's1'), _text('b', 'hi')]);
    expect(part.entities.map((entity) => entity.id.value), ['a', 'b']);
    expect(part, isNot(EntitiesPart([_text('b', 'hi'), _sticker('a', 's1')])));
  });

  test('a blank text does not exist', () {
    expect(EntitiesPart([_text('a', '')]).isIdentity, isTrue);
    expect(EntitiesPart([_text('a', ' \n')]).isIdentity, isTrue);
    expect(EntitiesPart([_text('a', 'x')]).isIdentity, isFalse);
  });

  test('two entities with one id are refused', () {
    expect(
      () => EntitiesPart([_text('a', 'x'), _sticker('a', 's')]),
      throwsArgumentError,
    );
  });

  test('an entity moves without its content being touched', () {
    final placement = EntityPlacement(
      center: SourcePoint(5, 6),
      scale: 2.5,
      angle: EditAngle.degrees(450),
      mirrored: true,
    );
    for (final entity in [
      _text('t', 'x'),
      _sticker('s', 'k'),
      _photo('p', 'photo.jpg'),
    ]) {
      final moved = entity.withPlacement(placement);
      expect(moved.placement, placement);
      expect(moved.placement.angle.degrees, 90);
      expect(moved, isNot(entity));
      expect(moved.withPlacement(entity.placement), entity);
    }
  });

  test('a scale is above zero', () {
    expect(() => _at(0, 0).copyWith(scale: 0), throwsArgumentError);
    expect(() => _at(0, 0).copyWith(scale: -1), throwsArgumentError);
  });

  test('inline pictures are ordered and stay inside the text', () {
    final late = InlinePicture(
      start: 3,
      end: 5,
      content: const HostContentKey('b'),
    );
    final early = InlinePicture(
      start: 0,
      end: 2,
      content: const HostContentKey('a'),
    );
    expect(_text('t', 'xx yy', pictures: [late, early]).pictures, [
      early,
      late,
    ]);
    expect(() => _text('t', 'xx', pictures: [late]), throwsArgumentError);
    expect(
      () => _text('t', 'xx yy', pictures: [early, early]),
      throwsArgumentError,
    );
    expect(
      () => InlinePicture(start: 2, end: 2, content: const HostContentKey('a')),
      throwsArgumentError,
    );
  });

  test('it lists the host content and the files it uses, once each', () {
    final part = EntitiesPart([
      _sticker('a', 's1'),
      _sticker('b', 's1'),
      _text(
        'c',
        'x',
        pictures: [
          InlinePicture(start: 0, end: 1, content: const HostContentKey('e1')),
        ],
      ),
      _photo('d', 'photo.jpg'),
    ]);
    expect(part.hostContent, {
      const HostContentKey('s1'),
      const HostContentKey('e1'),
    });
    expect(part.assets, {RecipeAssetId('photo.jpg')});
  });

  test('an asset id is a plain file name', () {
    for (final bad in ['', '.', '..', 'a/b', r'a\b', '../x', '.hidden']) {
      expect(() => RecipeAssetId(bad), throwsArgumentError, reason: bad);
    }
    expect(RecipeAssetId('mask-1_a.png').value, 'mask-1_a.png');
  });
}

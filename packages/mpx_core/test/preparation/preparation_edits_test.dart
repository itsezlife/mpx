import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

import '../edit/recipe_fixture.dart';

const _source = RecipeSource(
  MediaDimensions(1920, 1080),
  duration: Duration(seconds: 10),
);

EditRecipe _muted() =>
    EditRecipe(source: _source, video: const VideoPart(muted: true));

// Through JSON text, as a journal line would hold it.
Map<String, Object?> _stored(PreparationInput input) =>
    (jsonDecode(jsonEncode(const PreparationInputCodec().encode(input))) as Map)
        .cast<String, Object?>();

void main() {
  final edited = PreparationInput(
    '/picked/clip.mp4',
    mimeType: 'video/mp4',
    byteSize: 9000,
    edits: PreparationEdits(
      recipe: RecipeFixture.full(),
      settings: const ExportSettings(videoStep: CompressionPreset.high),
      overlay: RecipeAssetId('overlay.png'),
      still: RecipeAssetId('still.jpg'),
      directory: '/edits/7',
    ),
  );

  group('PreparationEdits', () {
    test('names its files by path inside the directory', () {
      final edits = edited.edits!;

      expect(edits.pathOf(edits.overlay!), '/edits/7/overlay.png');
      expect(edits.files, {
        '/edits/7/overlay.png',
        '/edits/7/still.jpg',
        '/edits/7/photo.jpg',
        '/edits/7/mask.png',
        '/edits/7/cover.jpg',
      });
    });

    test('needs the overlay of whatever is drawn over the video', () {
      final painted = RecipeFixture.full();
      for (final recipe in [
        EditRecipe(source: _source, paint: painted.paint),
        EditRecipe(source: _source, entities: painted.entities),
      ]) {
        expect(
          () => PreparationEdits(recipe: recipe, directory: '/edits'),
          throwsArgumentError,
        );
      }
      PreparationEdits(recipe: _muted(), directory: '/edits');
    });

    group('hold all that is drawn, or say what is missing:', () {
      final full = RecipeFixture.full();
      final still = EditRecipe(source: _source, paint: full.paint);
      final moving = EditRecipe(
        source: _source,
        entities: EntitiesPart([
          EditEntity.host(
            id: const EntityId('h'),
            placement: EntityPlacement(center: SourcePoint(40, 30)),
            content: const HostContentKey('sticker:7'),
            hint: HostContentHint.sticker,
            baseSize: SourceSize(100, 100),
            animated: true,
          ),
        ]),
      );
      final both = EditRecipe(
        source: _source,
        paint: full.paint,
        entities: moving.entities,
      );
      final image = RecipeAssetId('overlay.png');
      final whole = RecipeFixture.motion();
      final bare = EditMotion(overlays: whole.overlays);
      final photo = EditMotion(
        overlays: whole.overlays,
        picture: RecipeFixture.picture(),
      );
      for (final (name, recipe, overlay, motion, missing) in [
        ('nothing drawn', _muted(), null, null, null),
        ('stills, nothing', still, null, null, 'overlay'),
        ('stills, an image', still, image, null, null),
        ('moving, nothing', moving, null, null, 'motion'),
        ('moving, as a still', moving, image, null, null),
        ('moving, a loop', moving, null, bare, null),
        ('both, only a loop', both, null, bare, 'overlay'),
        ('both, an image below', both, image, bare, null),
        ('both, an image above', both, null, whole, null),
        ('both, in the picture', both, null, photo, null),
        ('both, twice below', both, image, photo, 'overlay'),
      ]) {
        test(name, () {
          PreparationEdits make() => PreparationEdits(
            recipe: recipe,
            overlay: overlay,
            motion: motion,
            directory: '/edits',
          );
          if (missing == null) {
            expect(make().motion, motion);
          } else {
            expect(
              make,
              throwsA(isArgumentError.having((e) => e.name, 'name', missing)),
            );
          }
        });
      }
    });

    test('name the files of the motion', () {
      final edits = PreparationEdits(
        recipe: _muted(),
        motion: RecipeFixture.motion(),
        directory: '/edits',
      );
      expect(edits.files, {
        '/edits/duck.mpxf',
        '/edits/cat.mpxf',
        '/edits/above.png',
      });
    });

    test('compare by value, inside their input too', () {
      PreparationInput input({bool photoHd = false, String at = '/a'}) =>
          PreparationInput(
            '/clip.mp4',
            edits: PreparationEdits(
              recipe: _muted(),
              settings: ExportSettings(photoHd: photoHd),
              directory: at,
            ),
          );

      expect(input(), input());
      expect(input().hashCode, input().hashCode);
      expect(input(photoHd: true), isNot(input()));
      expect(input(at: '/b'), isNot(input()));
      expect(const PreparationInput('/clip.mp4'), isNot(input()));
    });
  });

  group('an edited input in storage', () {
    test('round-trips whole', () {
      expect(const PreparationInputCodec().decode(_stored(edited)), edited);
    });

    test('takes a version of its own, so an older reader refuses it instead '
        'of sending the original', () {
      final encoded = const PreparationInputCodec().encode(
        PreparationInput(
          '/clip.mp4',
          edits: PreparationEdits(recipe: _muted(), directory: '/edits'),
        ),
      );

      expect(jsonDecode(jsonEncode(encoded)), {
        'v': 2,
        'path': '/clip.mp4',
        'mimeType': null,
        'byteSize': null,
        'edits': {
          'recipe': {
            'v': 1,
            'source': {'width': 1920, 'height': 1080, 'durationUs': 10000000},
            'video': {'v': 1, 'muted': true},
          },
          'settings': {'v': 1, 'photoHd': false},
          'overlay': null,
          'still': null,
          'directory': '/edits',
        },
      });
    });

    test('motion takes a version of its own as well', () {
      PreparationInput input(EditMotion motion) => PreparationInput(
        '/clip.mp4',
        edits: PreparationEdits(
          recipe: _muted(),
          motion: motion,
          directory: '/edits',
        ),
      );
      for (final motion in [
        RecipeFixture.motion(),
        RecipeFixture.motion(picture: RecipeFixture.picture()),
      ]) {
        final stored = _stored(input(motion));
        expect(stored['v'], 3);
        expect(const PreparationInputCodec().decode(stored), input(motion));

        // One that says 2 is not read as if nothing moved.
        final bare = _stored(input(motion));
        (bare['edits']! as Map).remove('motion');
        expect(
          () => const PreparationInputCodec().decode(bare),
          throwsFormatException,
        );
      }
    });

    test('one written before there was a still reads without it', () {
      final stored = _stored(edited);
      (stored['edits']! as Map).remove('still');
      final read = const PreparationInputCodec().decode(stored).edits!;
      expect(read.still, isNull);
      expect(read.overlay, edited.edits!.overlay);
    });

    test('an input without edits keeps the first version', () {
      expect(_stored(const PreparationInput('/clip.mp4'))['v'], 1);
    });

    test('is refused, naming the key, when any of it does not read', () {
      final broken = <String, void Function(Map<String, Object?> edits)>{
        'recipe': (edits) => edits.remove('recipe'),
        'settings': (edits) => edits['settings'] = 3,
        'directory': (edits) => edits.remove('directory'),
        'overlay': (edits) => edits['overlay'] = '../secret.png',
        'still': (edits) => edits['still'] = '../secret.png',
        'v': (edits) => (edits['recipe']! as Map)['v'] = 99,
      };
      broken.forEach((key, damage) {
        final stored = _stored(edited);
        damage((stored['edits']! as Map).cast());
        expect(
          () => const PreparationInputCodec().decode(stored),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              contains(key),
            ),
          ),
          reason: key,
        );
      });

      // The overlay is gone, and what it held is not said to be.
      final bare = _stored(edited);
      (bare['edits']! as Map)['overlay'] = null;
      expect(
        () => const PreparationInputCodec().decode(bare),
        throwsFormatException,
      );
      expect(
        () => const PreparationInputCodec().decode(
          _stored(edited)..remove('edits'),
        ),
        throwsFormatException,
      );
    });
  });
}

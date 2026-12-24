import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

import 'recipe_fixture.dart';

const _codec = EditRecipeCodec();
const _bytes = EditRecipeBytesCodec();

// A fresh, growable copy of the encoded form, as JSON text would give it.
Map<String, Object?> _encoded([EditRecipe? recipe]) =>
    jsonDecode(jsonEncode(_codec.encode(recipe ?? RecipeFixture.full())))
        as Map<String, Object?>;

// The encoded full recipe with the value at [path] replaced.
Map<String, Object?> _with(List<Object> path, Object? value) {
  final root = _encoded();
  Object? node = root;
  for (final step in path.take(path.length - 1)) {
    node = switch (node) {
      final Map<String, Object?> map => map[step],
      final List<Object?> list => list[step as int],
      _ => fail('No $path in the encoded form'),
    };
  }
  switch (node) {
    case final Map<String, Object?> map:
      map[path.last as String] = value;
    case final List<Object?> list:
      list[path.last as int] = value;
    default:
      fail('No $path in the encoded form');
  }
  return root;
}

Matcher _formatErrorNaming(String field) => throwsA(
  isA<FormatException>().having((e) => e.message, 'message', contains(field)),
);

void main() {
  test('a recipe with every field round-trips', () {
    final recipe = RecipeFixture.full();
    expect(_codec.decode(_encoded()), recipe);
    expect(_bytes.decode(_bytes.encode(recipe)), recipe);
  });

  test('an empty recipe writes its version and its source only', () {
    final recipe = EditRecipe(
      source: const RecipeSource(MediaDimensions(40, 30)),
    );
    expect(_codec.encode(recipe), {
      'v': 1,
      'source': {'width': 40, 'height': 30},
    });
    expect(_codec.decode(_encoded(recipe)), recipe);
  });

  test('one part encodes with no trace of the others', () {
    final recipe = EditRecipe(
      source: const RecipeSource(MediaDimensions(4000, 3000)),
      geometry: GeometryPart(
        center: SourcePoint(2000, 1500),
        size: SourceSize(1000, 1000),
        ratio: EditRatio(1, 1),
      ),
    );
    // Lengths in 1/64 of a pixel, angles in 1/4096 of a degree.
    expect(_codec.encode(recipe)['geometry'], {
      'v': 1,
      'x': 128000,
      'y': 96000,
      'width': 64000,
      'height': 64000,
      'angle': 0,
      'quarterTurns': 0,
      'mirrored': false,
      'ratio': [1, 1],
    });
    expect(_codec.encode(recipe).keys, ['v', 'source', 'geometry']);
  });

  test('equal recipes give equal bytes', () {
    final built = RecipeFixture.full();
    expect(_bytes.encode(built), _bytes.encode(RecipeFixture.full()));
    expect(
      _bytes.encode(_bytes.decode(_bytes.encode(built))),
      _bytes.encode(built),
    );
  });

  test('stroke points are stored as steps from the point before', () {
    final recipe = EditRecipe(
      source: const RecipeSource(MediaDimensions(100, 100)),
      cutout: CutoutPart(
        strokes: [
          MaskStroke(
            mode: MaskMode.erase,
            size: 1,
            path: StrokePath([
              StrokePoint(1, 2),
              StrokePoint(3, 1, width: 0.5),
            ]),
          ),
        ],
      ),
    );
    final cutout = _codec.encode(recipe)['cutout']! as Map<String, Object?>;
    final stroke = (cutout['strokes']! as List).single as Map<String, Object?>;
    expect(stroke['points'], [64, 128, 256, 128, -64, -128]);
  });

  test('a long paint session stays small', () {
    final path = StrokePath([
      for (var i = 0; i < 45; i++)
        StrokePoint(100 + i * 7.3, 200 + i * 3.1, width: 0.6 + (i % 5) * 0.08),
    ]);
    final recipe = EditRecipe(
      source: const RecipeSource(MediaDimensions(4000, 3000)),
      paint: PaintPart([
        for (var i = 0; i < 1000; i++)
          PaintItem.stroke(
            brush: PaintBrush.pen,
            color: RecipeFixture.red,
            size: 20,
            path: path,
          ),
      ]),
    );
    final bytes = _bytes.encode(recipe);
    expect(bytes.length, lessThan(1000 * 1000));
    expect(_bytes.decode(bytes), recipe);
  });

  group('versions', () {
    test('a newer envelope or part says so', () {
      for (final path in [
        ['v'],
        ['geometry', 'v'],
        ['adjust', 'v'],
        ['paint', 'v'],
        ['entities', 'v'],
        ['cutout', 'v'],
        ['video', 'v'],
      ]) {
        expect(
          () => _codec.decode(_with(path, 2)),
          throwsA(isA<RecipeVersionException>()),
          reason: '$path',
        );
      }
    });

    test('a version that is none is corrupt', () {
      for (final version in [null, 0, '1', 1.5]) {
        expect(
          () => _codec.decode(_with(['v'], version)),
          throwsA(
            isA<FormatException>().having(
              (e) => e,
              'type',
              isNot(isA<RecipeVersionException>()),
            ),
          ),
          reason: '$version',
        );
      }
    });
  });

  group('corrupt input names the field', () {
    final cases = <(List<Object>, Object?, String)>[
      (['source'], null, 'source'),
      (['source', 'width'], 0, 'source.width'),
      (['source', 'durationUs'], -1, 'source.durationUs'),
      (['mask'], <String, Object?>{}, 'mask'),
      (['geometry'], 3, 'geometry'),
      (['geometry', 'x'], '1', 'geometry.x'),
      (['geometry', 'width'], 0, 'geometry.width'),
      (['geometry', 'quarterTurns'], 4, 'geometry.quarterTurns'),
      (['geometry', 'ratio'], [4], 'geometry.ratio'),
      (['geometry', 'ratio'], [4, 0], 'geometry.ratio'),
      (['geometry', 'skew'], 1, 'geometry.skew'),
      (['adjust', 'values', 'glow'], 1, 'adjust.values.glow'),
      (['adjust', 'values', 'fade'], -5, 'adjust.values.fade'),
      (['adjust', 'values', 'exposure'], 100001, 'adjust.values.exposure'),
      (['adjust', 'tints', 'shadows', 'color'], -1, 'shadows.color'),
      (['adjust', 'blur', 'shape'], 'square', 'adjust.blur.shape'),
      (['adjust', 'blur', 'size'], 16000, 'adjust.blur.size'),
      (['adjust', 'curves', 'red'], [0, 1], 'adjust.curves.red'),
      (['paint', 'items'], null, 'paint.items'),
      (['paint', 'items', 0, 'type'], 'cloud', 'paint.items[0].type'),
      (['paint', 'items', 0, 'brush'], 'mop', 'paint.items[0].brush'),
      (['paint', 'items', 0, 'points'], [1, 2], 'paint.items[0].points'),
      (['paint', 'items', 0, 'points'], <int>[], 'paint.items[0].points'),
      (['paint', 'items', 0, 'points', 2], -9, 'paint.items[0].points'),
      (['paint', 'items', 0, 'points', 1], 'a', 'paint.items[0].points'),
      (['entities', 'items', 0, 'scale'], 0, 'entities.items[0].scale'),
      (['entities', 'items', 1, 'id'], 't', 'entities.items[1].id'),
      (['entities', 'items', 1, 'content'], '', 'entities.items[1].content'),
      (['entities', 'items', 2, 'asset'], '../x', 'entities.items[2].asset'),
      (
        ['entities', 'items', 0, 'pictures', 0, 'end'],
        99,
        'entities.items[0].pictures',
      ),
      (['cutout', 'baseMask'], 'a/b', 'cutout.baseMask'),
      (['cutout', 'outline'], 100001, 'cutout.outline'),
      (['video', 'trim', 'endUs'], 5, 'video.trim'),
      (['video', 'muted'], 'yes', 'video.muted'),
      (['video', 'cover'], <String, Object?>{}, 'video.cover'),
    ];
    for (final (path, value, field) in cases) {
      test('${path.join('.')} = $value', () {
        expect(
          () => _codec.decode(_with(path, value)),
          _formatErrorNaming(field),
        );
      });
    }

    test('bytes that are not a JSON object', () {
      for (final bytes in [
        <int>[],
        [0xFF, 0xFE],
        utf8.encode('[]'),
        utf8.encode('{"v":1'),
      ]) {
        expect(() => _bytes.decode(bytes), throwsFormatException);
      }
    });
  });

  group('restoring a stored recipe', () {
    final recipe = RecipeFixture.full();
    final stored = _bytes.encode(recipe);

    test('gives the recipe when its files are there', () {
      final restored = RestoredRecipe.read(stored, hasAsset: (_) => true);
      expect(restored, RestoredRecipe.ready(recipe));
      expect(restored.recipeOrNull, recipe);
    });

    test('a missing file gives no recipe, and names the file', () {
      final restored = RestoredRecipe.read(
        stored,
        hasAsset: (asset) => asset != RecipeAssetId('mask.png'),
      );
      expect(
        restored,
        isA<RestoredRecipe$MissingAssets>().having(
          (state) => state.assets,
          'assets',
          {RecipeAssetId('mask.png')},
        ),
      );
      expect(restored.recipeOrNull, isNull);
    });

    test('corrupt and newer input are told apart', () {
      RestoredRecipe read(Map<String, Object?> json) => RestoredRecipe.read(
        utf8.encode(jsonEncode(json)),
        hasAsset: (_) => true,
      );
      expect(read(_with(['paint'], 1)), isA<RestoredRecipe$Corrupt>());
      expect(read(_with(['v'], 2)), isA<RestoredRecipe$NewerVersion>());
      expect(
        RestoredRecipe.read(const [1, 2], hasAsset: (_) => true),
        isA<RestoredRecipe$Corrupt>(),
      );
    });
  });

  group('export settings', () {
    const codec = ExportSettingsCodec();

    test('round-trip', () {
      for (final settings in [
        const ExportSettings(),
        const ExportSettings(photoHd: true),
        const ExportSettings(cornerRadius: 0),
        const ExportSettings(cornerRadius: 0.12),
        for (final step in CompressionPreset.values)
          ExportSettings(videoStep: step),
      ]) {
        final json = jsonDecode(jsonEncode(codec.encode(settings)));
        expect(codec.decode(json as Map<String, Object?>), settings);
      }
    });

    test('fail typed', () {
      expect(
        () => codec.decode(const {'v': 1, 'photoHd': 1}),
        _formatErrorNaming('photoHd'),
      );
      expect(
        () => codec.decode(const {
          'v': 1,
          'photoHd': false,
          'cornerRadius': 600000,
        }),
        _formatErrorNaming('cornerRadius'),
      );
      expect(
        () => codec.decode(const {
          'v': 1,
          'photoHd': false,
          'videoStep': 'giant',
        }),
        _formatErrorNaming('videoStep'),
      );
      expect(
        () => codec.decode(const {'v': 2, 'photoHd': false}),
        throwsA(isA<RecipeVersionException>()),
      );
    });
  });
}

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

import 'recipe_fixture.dart';

const _codec = EditMotionCodec();

Map<String, Object?> _stored(EditMotion motion) =>
    jsonDecode(jsonEncode(_codec.encode(motion))) as Map<String, Object?>;

void main() {
  final whole = RecipeFixture.motion(picture: RecipeFixture.picture());

  test('something moves in it, and it names every file once', () {
    expect(() => EditMotion(overlays: const []), throwsArgumentError);
    final twice = EditMotion(
      overlays: [whole.overlays.first, whole.overlays.first],
    );
    expect(twice.assets, {RecipeAssetId('duck.mpxf')});
    expect(whole.assets.map((asset) => asset.value), [
      'duck.mpxf',
      'cat.mpxf',
      'above.png',
      'picture.png',
    ]);
  });

  test('is a value', () {
    final same = RecipeFixture.motion(picture: RecipeFixture.picture());
    expect(same, whole);
    expect(same.hashCode, whole.hashCode);
    expect(RecipeFixture.motion(), isNot(whole));
    expect(
      EditMotion(overlays: whole.overlays.reversed.toList()),
      isNot(EditMotion(overlays: whole.overlays)),
    );
  });

  test('a picture is a silent video that is always encoded', () {
    final video = RecipeFixture.picture().video;
    expect(video.hasAudio, isFalse);
    expect(video.duration, const Duration(seconds: 3));
    final output = VideoOutput.of(video, step: CompressionPreset.side854);
    expect(output.compression.passthrough, isFalse);
    expect(output.compression.size, const MediaDimensions(854, 480));
  });

  group('in storage', () {
    test('round-trips, with the picture and without', () {
      for (final motion in [whole, RecipeFixture.motion()]) {
        expect(_codec.decode(_stored(motion)), motion);
      }
    });

    test('has whole numbers only', () {
      final motion = EditMotion(overlays: [whole.overlays.first]);
      expect(_stored(motion), {
        'v': 1,
        'overlays': [
          {
            'loop': 'duck.mpxf',
            'periodUs': 2017000,
            'frameRate': 30,
            'x': 2592,
            'y': 1920,
            'width': 7680,
            'height': 5776,
            'angle': -51200,
            'mirrored': true,
          },
        ],
      });
    });

    test('is refused, naming the field, when any of it does not read', () {
      final broken = <String, void Function(Map<String, Object?> map)>{
        'overlays': (map) => map['overlays'] = <Object?>[],
        'overlays[0].loop': (map) =>
            ((map['overlays']! as List).first as Map)['loop'] = '../a',
        'overlays[1].periodUs': (map) =>
            ((map['overlays']! as List).last as Map)['periodUs'] = 0,
        'above': (map) => map['above'] = 4,
        'picture.width': (map) => (map['picture']! as Map)['width'] = 0,
        'picture.more': (map) => (map['picture']! as Map)['more'] = 0,
        'more': (map) => map['more'] = 1,
      };
      broken.forEach((field, damage) {
        final stored = _stored(whole);
        damage(stored);
        expect(
          () => _codec.decode(stored),
          throwsA(
            isFormatException.having(
              (error) => error.message,
              'message',
              contains('"$field"'),
            ),
          ),
          reason: field,
        );
      });
      expect(
        () => _codec.decode(_stored(whole)..['v'] = 2),
        throwsA(isA<RecipeVersionException>()),
      );
    });
  });
}

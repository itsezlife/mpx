import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

// The size the engine decodes [picture] at for [spec]: fitted inside it,
// its proportion kept, never scaled up (the image decoder's rule).
Size _decoded(Size picture, AssetSpec spec) {
  final scale = math.min(
    1,
    math.min(
      spec.pixelWidth / picture.width,
      spec.pixelHeight / picture.height,
    ),
  );
  return Size(
    (picture.width * scale).roundToDouble(),
    (picture.height * scale).roundToDouble(),
  );
}

void main() {
  const cover = AssetProfile(fit: AssetFit.cover);
  const contain = AssetProfile();
  const photo = Size(1280, 960);

  group('picture', () {
    test('a cover box decodes the picture just large enough to fill it, '
        'its sides on the ladder', () {
      // A 4:3 photo in a 347 x 260 dp box at 2.625: 911 x 683 px.
      final preset = AssetPresets.picture(
        size: const Size(347, 260),
        pictureSize: photo,
        devicePixelRatio: 2.625,
        profile: cover,
      );
      final decoded = _decoded(photo, preset.spec);

      expect(preset.size, const Size(347, 260));
      expect(preset.profile, cover);
      expect(decoded.width, greaterThanOrEqualTo(911));
      expect(decoded.height, greaterThanOrEqualTo(683));
      expect(decoded.width, lessThanOrEqualTo(911 * 1.25));
    });

    test('a cover box of another proportion is still filled: the picture '
        'covers the short side', () {
      // A square album tile of 164 dp at 2.625 (431 px) cut from the photo.
      final preset = AssetPresets.picture(
        size: const Size.square(164),
        pictureSize: photo,
        devicePixelRatio: 2.625,
        profile: cover,
      );
      final decoded = _decoded(photo, preset.spec);

      expect(decoded.height, greaterThanOrEqualTo(431));
      expect(decoded.height, lessThanOrEqualTo(431 * 1.25));
      expect(decoded.width, greaterThan(decoded.height));
    });

    test('a contain box decodes the picture fitted inside it', () {
      final preset = AssetPresets.picture(
        size: const Size.square(200),
        pictureSize: photo,
        devicePixelRatio: 2,
        profile: contain,
      );
      final decoded = _decoded(photo, preset.spec);

      expect(decoded.width, greaterThanOrEqualTo(400));
      expect(decoded.width, lessThanOrEqualTo(400 * 1.25));
      expect(decoded.height, lessThan(400));
    });

    test('a picture smaller than its box is asked for at its own size', () {
      final preset = AssetPresets.picture(
        size: const Size(300, 225),
        pictureSize: const Size(320, 240),
        devicePixelRatio: 3,
        profile: cover,
      );

      expect(preset.spec, const AssetSpec(pixelWidth: 320, pixelHeight: 240));
    });

    test('a box that wavers by a pixel asks for the same spec', () {
      AssetSpec specOf(double width) => AssetPresets.picture(
        size: Size(width, width * 0.75),
        pictureSize: photo,
        devicePixelRatio: 2.625,
        profile: cover,
      ).spec;

      expect(specOf(300), specOf(300.4));
    });

    test('maxPixelExtent caps the longer side', () {
      final preset = AssetPresets.picture(
        size: const Size(1600, 1200),
        pictureSize: const Size(4000, 3000),
        devicePixelRatio: 2,
        profile: cover,
        maxPixelExtent: 1280,
      );

      expect(
        math.max(preset.spec.pixelWidth, preset.spec.pixelHeight),
        lessThanOrEqualTo(1280),
      );
    });

    test('without a picture size the box is decoded on its rung', () {
      final preset = AssetPresets.picture(
        size: const Size(160, 90),
        devicePixelRatio: 2,
        profile: cover,
      );

      expect(preset.spec, const AssetSpec(pixelWidth: 320, pixelHeight: 205));
    });
  });
}

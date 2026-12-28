import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

const _red = EditColor(0xFFFF0000);

RegionalBlur _blur({
  RegionalBlurShape shape = RegionalBlurShape.radial,
  double centerX = 0.5,
  double centerY = 0.5,
  double size = 0.35,
  double falloff = 0.15,
  double intensity = 1,
}) => RegionalBlur(
  shape: shape,
  centerX: centerX,
  centerY: centerY,
  size: size,
  falloff: falloff,
  angle: EditAngle.degrees(90),
  intensity: intensity,
);

void main() {
  group('slider tools', () {
    // Tool, lowest and highest stored value, from the decision's table.
    const ranges = {
      AdjustTool.enhance: (0.0, 1.0),
      AdjustTool.exposure: (-1.0, 1.0),
      AdjustTool.contrast: (-1.0, 1.0),
      AdjustTool.saturation: (-1.0, 1.0),
      AdjustTool.warmth: (-1.0, 1.0),
      AdjustTool.fade: (0.0, 1.0),
      AdjustTool.highlights: (-1.0, 1.0),
      AdjustTool.shadows: (-1.0, 1.0),
      AdjustTool.vignette: (0.0, 1.0),
      AdjustTool.grain: (0.0, 1.0),
      AdjustTool.sharpen: (0.0, 1.0),
      AdjustTool.skin: (0.0, 1.0),
    };

    test('every tool clamps to its own range', () {
      expect(ranges.keys, unorderedEquals(AdjustTool.values));
      for (final MapEntry(key: tool, value: (low, high)) in ranges.entries) {
        final part = AdjustPart();
        expect(part.withValue(tool, 5).valueOf(tool), high, reason: tool.name);
        expect(part.withValue(tool, -5).valueOf(tool), low, reason: tool.name);
      }
    });

    test('a tool within the threshold of its default is absent', () {
      final part = AdjustPart(
        values: const {
          AdjustTool.exposure: 0,
          AdjustTool.contrast: 0.0049,
          AdjustTool.warmth: -0.0049,
          AdjustTool.fade: 0.01,
        },
      );
      expect(part.values, {AdjustTool.fade: 0.01});
      expect(part.valueOf(AdjustTool.contrast), 0);
    });

    test('the order values were set in does not matter', () {
      final one = AdjustPart()
          .withValue(AdjustTool.fade, 0.2)
          .withValue(AdjustTool.exposure, 0.3);
      final other = AdjustPart()
          .withValue(AdjustTool.exposure, 0.3)
          .withValue(AdjustTool.fade, 0.2);
      expect(one, other);
      expect(one.hashCode, other.hashCode);
      expect(one.values.keys, other.values.keys);
    });

    test('setting a tool back to its default gives the identity', () {
      final part = AdjustPart().withValue(AdjustTool.grain, 0.4);
      expect(part.isIdentity, isFalse);
      expect(part.withValue(AdjustTool.grain, 0).isIdentity, isTrue);
      expect(part.withValue(AdjustTool.grain, 0), AdjustPart());
    });
  });

  group('tints', () {
    test('a tint without intensity is absent', () {
      final part = AdjustPart(
        tints: {
          AdjustTintRange.shadows: AdjustTint(_red, intensity: 0),
          AdjustTintRange.highlights: AdjustTint(_red, intensity: 0.5),
        },
      );
      expect(part.tints.keys, [AdjustTintRange.highlights]);
      expect(
        part.withTint(AdjustTintRange.highlights, null).isIdentity,
        isTrue,
      );
    });

    test('a tint colour is opaque: its strength is the intensity', () {
      expect(
        AdjustTint(const EditColor(0x20FF0000), intensity: 0.5).color,
        _red,
      );
    });
  });

  group('regional blur', () {
    test('its limits hold at construction', () {
      final blur = _blur(centerX: -1, centerY: 2, size: 0.05, falloff: 0.02);
      expect((blur.centerX, blur.centerY), (0, 1));
      expect(blur.falloff, 0.1);
      expect(blur.size, closeTo(0.12, 1e-9));
    });

    test('without intensity it is absent', () {
      expect(AdjustPart(blur: _blur(intensity: 0)).blur, isNull);
      expect(AdjustPart(blur: _blur()).isIdentity, isFalse);
    });
  });

  group('curves', () {
    test('untouched curves are linear and identity', () {
      expect(ToneCurve.linear.levels, [0, 0.25, 0.5, 0.75, 1]);
      expect(ToneCurve(const [0, 0.25, 0.501, 0.75, 1]), ToneCurve.linear);
      expect(ToneCurves.linear.isIdentity, isTrue);
      expect(AdjustPart(curves: ToneCurves.linear).isIdentity, isTrue);
    });

    test('one level of one channel is a change', () {
      final curves = ToneCurves.linear.withChannel(
        CurveChannel.red,
        ToneCurve.linear.withLevel(ToneLevel.midtones, 0.7),
      );
      final part = AdjustPart(curves: curves);
      expect(part.isIdentity, isFalse);
      expect(part.curves.of(CurveChannel.red).levels[2], 0.7);
      expect(part.curves.of(CurveChannel.all), ToneCurve.linear);
      expect(part.withCurves(ToneCurves.linear), AdjustPart());
    });

    test('levels clamp, and there are five', () {
      expect(ToneCurve(const [-1, 0, 0.5, 1, 3]).levels, [0, 0, 0.5, 1, 1]);
      expect(() => ToneCurve(const [0, 1]), throwsArgumentError);
    });
  });
}

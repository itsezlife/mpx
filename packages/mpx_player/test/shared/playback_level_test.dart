import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';

void main() {
  Float32List drawn(int count, double Function(int at) sample) =>
      Float32List.fromList([for (var i = 0; i < count; i++) sample(i)]);

  // The strength at [bin] by the sum that defines it.
  double strength(Float32List sound, int bin) {
    var real = 0.0;
    var imaginary = 0.0;
    for (var i = 0; i < sound.length; i++) {
      final angle = 2 * math.pi * bin * i / sound.length;
      real += sound[i] * math.cos(angle);
      imaginary -= sound[i] * math.sin(angle);
    }
    return math.sqrt(real * real + imaginary * imaginary);
  }

  test('P-51 what each preset reads', () {
    expect(
      {
        for (final platform in SoundPlatform.values)
          platform: switch (SharedPlayerPolicy.of(platform).level) {
            final rule? =>
              '${rule.runtimeType} ${rule.kinds.map((kind) => kind.name)} '
                  '${rule.every.inMilliseconds}',
            null => null,
          },
      },
      {
        SoundPlatform.android: 'PlaybackSpectrumRule (voiceMessage, music) 64',
        SoundPlatform.ios: 'PlaybackPeakRule (voiceMessage) 25',
        SoundPlatform.desktop: null,
        SoundPlatform.web: null,
      },
    );
  });

  test('the peak: the loudest sample either way, times its gain', () {
    const rule = PlaybackPeakRule();
    final sound = drawn(1200, (i) => i == 700 ? -.1 : .05);
    expect(rule.levelOf(sound).loudness, closeTo(.8192, .0001));
    expect(rule.levelOf(sound).bands, isEmpty);
    expect(rule.levelOf(Float32List(0)), PlaybackLevel.silent);
  });

  group('the spectrum:', () {
    const rule = PlaybackSpectrumRule();
    final random = math.Random(7);
    final loud = drawn(1024, (_) => random.nextDouble() * 1.8 - .9);

    test('the strength of six frequencies, 1 at most', () {
      final level = rule.levelOf(loud);
      expect(level.bands, hasLength(6));
      for (var band = 0; band < 6; band++) {
        final wanted = math.min(1, strength(loud, band * (1024 ~/ 6)) / 30);
        expect(level.bands[band], closeTo(wanted, .001), reason: '$band');
      }
    });

    test('the loudness is the mean strength of all', () {
      var sum = 0.0;
      for (var bin = 0; bin < 1024; bin++) {
        sum += math.pow(math.min(1, strength(loud, bin) / 30), 2);
      }
      expect(rule.levelOf(loud).loudness, closeTo(math.sqrt(sum / 1024), .001));
    });

    test('what is quieter than its floor is silence', () {
      final quiet = drawn(1024, (i) => loud[i] / 4);
      expect(rule.levelOf(quiet), PlaybackLevel.silent);
      const lower = PlaybackSpectrumRule(floor: .05);
      expect(lower.levelOf(quiet).loudness, inExclusiveRange(.05, .4));
    });

    test('takes fewer samples than it asks for', () {
      final part = Float32List.sublistView(loud, 0, 600);
      final padded = Float32List(1024)..setAll(0, part);
      expect(rule.levelOf(part), rule.levelOf(padded));
      expect(rule.levelOf(Float32List(0)), PlaybackLevel.silent);
    });
  });
}

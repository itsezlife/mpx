import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/edit/adjust_part.dart';
import 'package:mpx_core/src/edit/edit_color.dart';
import 'package:mpx_core/src/edit/source_space.dart';
import 'package:mpx_core/src/video/video_effect_chain.dart';

/// What a [VideoEffectChain] contract run needs.
final class VideoEffectChainHarness {
  /// Creates a harness around [chain].
  const VideoEffectChainHarness({required this.chain, required this.release});

  /// The implementation under test, of a player that is live.
  final VideoEffectChain chain;

  /// Releases the player the chain belongs to.
  final FutureOr<void> Function() release;
}

/// The contract every [VideoEffectChain] meets: live values, what it cannot
/// draw left out, silence once its player is gone. How the frames look is the
/// implementation's own test.
abstract final class VideoEffectChainContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<VideoEffectChainHarness> Function() create) {
    group('VideoEffectChain contract', () {
      late VideoEffectChainHarness harness;
      late VideoEffectChain chain;

      setUp(() async {
        harness = await create();
        chain = harness.chain;
      });
      tearDown(() => harness.release());

      test('starts untouched', () {
        expect(chain.adjust.value, isNull);
      });

      test('draws what it supports and leaves the rest out', () {
        chain.setAdjust(_everything);

        final drawn = chain.support.of(_everything);
        expect(chain.adjust.value, drawn.isIdentity ? null : drawn);
      });

      test('tells of a change once, and of the same value never', () {
        final part = chain.support.of(_everything);
        if (part.isIdentity) return markTestSkipped('draws nothing');
        var heard = 0;
        chain.adjust.addListener(() => heard++);

        chain
          ..setAdjust(part)
          ..setAdjust(chain.support.of(_everything));

        expect(heard, 1);
      });

      test('null and a part without a change are untouched frames', () {
        chain
          ..setAdjust(_everything)
          ..setAdjust(null);
        expect(chain.adjust.value, isNull);

        chain
          ..setAdjust(_everything)
          ..setAdjust(AdjustPart());
        expect(chain.adjust.value, isNull);
      });

      test('does nothing once its player is released', () async {
        await harness.release();
        var heard = 0;
        chain.adjust.addListener(() => heard++);

        chain.setAdjust(_everything);

        expect(heard, 0);
      });
    });
  }

  static final AdjustPart _everything = AdjustPart(
    values: {for (final tool in AdjustTool.values) tool: 0.5},
    tints: {
      for (final range in AdjustTintRange.values)
        range: AdjustTint(const EditColor(0xFFFF8800), intensity: 0.5),
    },
    blur: RegionalBlur(
      shape: RegionalBlurShape.radial,
      size: 0.35,
      falloff: 0.15,
      angle: EditAngle.zero,
      intensity: 0.5,
    ),
    curves: ToneCurves(all: ToneCurve(const [0.1, 0.25, 0.5, 0.75, 0.9])),
  );
}

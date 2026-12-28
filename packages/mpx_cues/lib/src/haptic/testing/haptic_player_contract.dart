import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_cues/src/haptic/haptic_kind.dart';
import 'package:mpx_cues/src/haptic/haptic_pattern.dart';
import 'package:mpx_cues/src/haptic/haptic_player.dart';

/// The contract every [HapticPlayer] meets; see its documentation. What a
/// kind feels like is for a hand to check.
abstract final class HapticPlayerContract {
  /// Runs it as a test group. [create] builds a fresh player for each test.
  static void run(FutureOr<HapticPlayer> Function() create) {
    group('HapticPlayer contract', () {
      late HapticPlayer player;

      setUp(() async => player = await create());

      for (final kind in HapticKind.values) {
        test('plays ${kind.name}, announced or not', () async {
          player
            ..play(kind)
            ..prepare(kind)
            ..play(kind);
          // A failure on the platform's side would come up unhandled here.
          await pumpEventQueue();
        });
      }

      const on = HapticSegment.on(Duration(milliseconds: 1));
      const off = HapticSegment.off(Duration(milliseconds: 1));
      const none = HapticSegment.on(Duration.zero);
      for (final (what, segments) in [
        ('that begins on', const [on, off, on]),
        ('that begins still', const [off, on, off]),
        (
          'of strengths',
          const [
            HapticSegment.on(Duration(milliseconds: 1), strength: 0.01),
            HapticSegment.on(Duration(milliseconds: 1), strength: 1),
            on,
          ],
        ),
        ('with a part of no length', const [none, on, none, off]),
        ('that is never on', const [off, none]),
        ('of nothing', const <HapticSegment>[]),
      ]) {
        test('plays a pattern $what', () async {
          final pattern = HapticPattern(segments, nearest: HapticKind.light);
          expect(
            () => player
              ..playPattern(pattern)
              ..playPattern(pattern),
            returnsNormally,
          );
          await pumpEventQueue();
        });
      }

      test('says the same of patterns after one was played', () async {
        final support = player.patternSupport;
        expect(
          () => player.playPattern(
            const HapticPattern([on], nearest: HapticKind.light),
          ),
          returnsNormally,
        );
        await pumpEventQueue();
        expect(player.patternSupport, support);
      });

      test('takes many at once', () async {
        for (var i = 0; i < 50; i++) {
          player
            ..prepare(HapticKind.selection)
            ..play(HapticKind.selection);
        }
        await pumpEventQueue();
      });
    });
  }
}

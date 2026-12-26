import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_cues/src/haptic/haptic_kind.dart';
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

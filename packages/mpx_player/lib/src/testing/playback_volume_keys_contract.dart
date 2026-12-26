import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_player/src/shared/playback_volume_keys.dart';

/// The contract every [PlaybackVolumeKeys] meets; see its documentation.
abstract final class PlaybackVolumeKeysContract {
  /// Runs it as a test group. [create] makes new keys, and [press] presses one
  /// once and tells whether the press was used up.
  static void run<K extends PlaybackVolumeKeys>({
    required K Function() create,
    required FutureOr<bool> Function(K keys) press,
  }) {
    group('PlaybackVolumeKeys contract', () {
      late K keys;
      late List<String> told;

      setUp(() {
        keys = create();
        told = [];
      });

      PlaybackVolumeKeyListener listener(String name, {bool uses = false}) {
        bool hear() {
          told.add(name);
          return uses;
        }

        addTearDown(() => keys.removeListener(hear));
        return hear;
      }

      testWidgets('a press nobody hears is not used', (_) async {
        expect(await press(keys), isFalse);
      });

      testWidgets('tells the last one first, until one uses it', (_) async {
        keys
          ..addListener(listener('below'))
          ..addListener(listener('uses', uses: true))
          ..addListener(listener('front'));
        expect(await press(keys), isTrue);
        expect(told, ['front', 'uses']);
      });

      testWidgets('one that nobody uses is left to the system', (_) async {
        keys.addListener(listener('one'));
        expect(await press(keys), isFalse);
        expect(told, ['one']);
      });

      testWidgets('a removed one hears nothing', (_) async {
        final one = listener('one', uses: true);
        keys
          ..addListener(one)
          ..removeListener(one);
        expect(await press(keys), isFalse);
        expect(told, isEmpty);
      });
    });
  }
}

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

void main() {
  Future<bool> press(LogicalKeyboardKey key) async {
    final used = await simulateKeyDownEvent(key, platform: 'android');
    await simulateKeyUpEvent(key, platform: 'android');
    return used;
  }

  group('FakePlaybackVolumeKeys', () {
    PlaybackVolumeKeysContract.run(
      create: FakePlaybackVolumeKeys.new,
      press: (keys) => keys.press(),
    );
  });

  group('KeyboardVolumeKeys', () {
    PlaybackVolumeKeysContract.run(
      create: KeyboardVolumeKeys.new,
      press: (_) => press(LogicalKeyboardKey.audioVolumeUp),
    );

    testWidgets('hears up and down once each, and no other key', (_) async {
      var told = 0;
      bool hear() {
        told++;
        return true;
      }

      final keys = KeyboardVolumeKeys()..addListener(hear);
      expect(await press(LogicalKeyboardKey.audioVolumeDown), isTrue);
      expect(told, 1);
      const up = LogicalKeyboardKey.audioVolumeUp;
      await simulateKeyDownEvent(up, platform: 'android');
      // Held, it changes the volume.
      expect(await simulateKeyRepeatEvent(up, platform: 'android'), isFalse);
      await simulateKeyUpEvent(up, platform: 'android');
      expect(told, 2);
      expect(await press(LogicalKeyboardKey.keyA), isFalse);
      expect(told, 2);
      keys.removeListener(hear);
      expect(await press(up), isFalse);
    });
  });
}

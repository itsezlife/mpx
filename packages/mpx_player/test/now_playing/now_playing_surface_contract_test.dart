import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

void main() {
  group('FakeNowPlayingSurface', () {
    NowPlayingSurfaceContract.run(() {
      final surface = FakeNowPlayingSurface();
      return NowPlayingSurfaceSubject(
        surface: surface,
        read: () => surface.reading,
        press: surface.press,
        wakes: () => surface.state.wakes,
      );
    });

    test('lets a test read every part', () {
      final surface = FakeNowPlayingSurface()
        ..show(
          const NowPlayingState$Shown(
            item: PlaybackItem(
              key: PlaybackItemKey('here', 'song'),
              kind: SoundKind.music,
              media: MediaKey.remote('song'),
              mimeType: 'audio/mpeg',
            ),
            details: NowPlayingDetails(title: 'A song', performer: 'A band'),
            status: NowPlayingStatus.playing,
            position: Duration(seconds: 5),
            duration: Duration(minutes: 3),
            speed: 2,
          ),
        );
      final reading = surface.reading!;
      expect(reading.position, const Duration(seconds: 5));
      expect(reading.duration, const Duration(minutes: 3));
      expect(reading.rate, 2);
      expect(reading.performer, 'A band');
      expect(reading.controls, isEmpty);
    });
  });
}

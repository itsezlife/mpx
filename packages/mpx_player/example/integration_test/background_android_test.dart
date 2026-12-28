import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player_example/local_media.dart';

import 'muted_backend.dart';

/// A shared player on an Android phone whose policy lets nothing play on out of
/// sight; that it does by default is in now_playing_android_test.dart. Alone in
/// its file: an app that has left may not bring itself back.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const probe = MethodChannel('dev.mpx.now_playing_probe');

  testWidgets('what may not play out of sight is paused there, and its entry', (
    _,
  ) async {
    runApp(
      const ColoredBox(
        color: Color(0xFFFFFFFF),
        child: Center(
          child: Text(
            'Leaving while a song plays, muted',
            textDirection: TextDirection.ltr,
            style: TextStyle(color: Color(0xFF000000), fontSize: 20),
          ),
        ),
      ),
    );
    final media = await LocalMedia.start();
    final sounds = SoundPolicies.of(SoundPlatform.android);
    final arbiter = PolicySoundArbiter(
      policy: sounds,
      hands: PlatformSoundHands.forPlatform()!,
    );
    final player = PolicySharedPlayer(
      backends: PlayerBackends(
        table: PlayerEngineTable.of(defaultTargetPlatform),
        backends: {PlayerEngineKind.system: MutedBackend(media.backend)},
      ),
      arbiter: arbiter,
      policy: SharedPlayerPolicy.of(
        SoundPlatform.android,
      ).copyWith(inBackground: const {}),
      routes: sounds.routes,
    );
    final publisher = NowPlayingPublisher(
      player: player,
      surface: AndroidNowPlayingSurface(),
      detailsOf: (_) =>
          ValueNotifier(const NowPlayingDetails(title: 'A song, muted')),
    );
    addTearDown(() async {
      publisher.dispose();
      player.dispose();
      await arbiter.dispose();
      await media.close();
    });
    player.play(
      const PlaybackItem(
        key: PlaybackItemKey('test', 'song'),
        kind: SoundKind.music,
        media: LocalMedia.clip,
        mimeType: 'audio/mp4',
      ),
    );
    for (
      var i = 0;
      i < 200 && player.music.state.value is! PlaybackSlotState$Playing;
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(player.music.state.value, isA<PlaybackSlotState$Playing>());

    await probe.invokeMethod<void>('leave');
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(player.music.state.value, isA<PlaybackSlotState$Paused>());
    final stood = player.music.position;
    final entry = (await probe.invokeMapMethod<String, Object?>('read'))!;
    expect(entry['isPlaying'], isFalse);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(player.music.position, stood);
  });
}

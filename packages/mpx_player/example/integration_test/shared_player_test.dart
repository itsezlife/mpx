import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player_example/local_media.dart';

/// The shared player over the platform's own engines and the platform's sound,
/// under the policies of the platform it runs on. Nothing is heard: it is
/// muted.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final platform = Platform.isMacOS
      ? SoundPlatform.desktop
      : Platform.isIOS
      ? SoundPlatform.ios
      : SoundPlatform.android;
  final isDesktop = platform == SoundPlatform.desktop;

  late LocalMedia media;
  late PolicySoundArbiter arbiter;
  late PolicySharedPlayer player;

  setUpAll(() async {
    media = await LocalMedia.start();
    runApp(
      const ColoredBox(
        color: Color(0xFFFFFFFF),
        child: Center(
          child: Text(
            'Playing voices and music, muted',
            textDirection: TextDirection.ltr,
            style: TextStyle(color: Color(0xFF000000), fontSize: 20),
          ),
        ),
      ),
    );
  });
  tearDownAll(() => media.close());

  setUp(() {
    final sounds = SoundPolicies.of(platform);
    arbiter = PolicySoundArbiter(
      policy: sounds,
      hands: PlatformSoundHands.forPlatform()!,
    );
    player = PolicySharedPlayer(
      backends: PlayerBackends(
        table: PlayerEngineTable.of(defaultTargetPlatform),
        backends: {PlayerEngineKind.system: media.backend},
      ),
      arbiter: arbiter,
      policy: SharedPlayerPolicy.of(platform),
      routes: sounds.routes,
    )..setMuted(muted: true);
  });
  tearDown(() async {
    player.dispose();
    await arbiter.dispose();
  });

  PlaybackItem item(
    String id,
    SoundKind kind, {
    MediaKey? key,
    String mimeType = 'audio/mp4',
  }) => PlaybackItem(
    key: PlaybackItemKey('test', id),
    kind: kind,
    media: key ?? LocalMedia.clip,
    mimeType: mimeType,
  );
  final song = item('song', SoundKind.music);
  final round = item('round', SoundKind.roundMessage);

  Future<void> until(String what, bool Function() done) async {
    for (var i = 0; i < 300; i++) {
      if (done()) return;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    fail(
      'never: $what; ${player.voice.state.value} ${player.music.state.value}',
    );
  }

  Future<void> moves(PlaybackSlot slot) async {
    final at = slot.position;
    await until(
      'the ${slot.kind.name} moves',
      () =>
          slot.state.value is PlaybackSlotState$Playing &&
          slot.position > at + const Duration(milliseconds: 500),
    );
  }

  testWidgets('a round over music, and what is left after it', (_) async {
    player.play(song);
    await moves(player.music);
    expect(player.music.picture.value, isNull);

    player.play(round);
    await moves(player.voice);
    await until(
      'the round shows a frame',
      () => player.voice.picture.value?.firstFrameRendered ?? false,
    );
    expect(
      player.music.state.value,
      isDesktop
          ? isA<PlaybackSlotState$Playing>()
          : isA<PlaybackSlotState$Paused>(),
    );

    player.voice.close();
    if (!isDesktop) player.music.play();
    await moves(player.music);
    expect(player.voice.state.value, isA<PlaybackSlotState$Empty>());
  });

  testWidgets(
    'two voices over an MP3, each to its end, at a speed of their own',
    (_) async {
      PlaybackItem voice(String id) => item(
        id,
        SoundKind.voiceMessage,
        key: LocalMedia.voice,
        mimeType: 'audio/ogg',
      );
      final first = voice('first');
      final second = voice('second');
      player.play(
        item(
          'mp3',
          SoundKind.music,
          key: LocalMedia.song,
          mimeType: 'audio/mpeg',
        ),
      );
      await moves(player.music);

      player.voice.setSpeed(2);
      player.play(
        first,
        queue: PlaybackList([first, second]),
        startAt: const Duration(seconds: 9),
      );
      await moves(player.voice);
      expect(player.voice.picture.value, isNull);
      expect(player.music.state.value, isA<PlaybackSlotState$Paused>());

      await until(
        'the second plays',
        () =>
            player.voice.state.value.item == second &&
            player.voice.state.value is PlaybackSlotState$Playing,
      );
      expect(player.voice.state.value.speed, 2);
      await until('the voices end', () => !player.voice.state.value.isOn);
      expect(player.voice.state.value, isA<PlaybackSlotState$Empty>());
    },
    // Apple's player opens no Ogg.
    skip: !Platform.isAndroid,
  );

  testWidgets('goes on through its queue and ends as the policy says', (
    _,
  ) async {
    final other = item('other', SoundKind.music);
    player.play(
      song,
      queue: PlaybackList([song, other]),
      startAt: const Duration(seconds: 11),
    );
    await until(
      'the next plays',
      () =>
          player.music.state.value.item == other &&
          player.music.state.value is PlaybackSlotState$Playing,
    );
    player.music.seekTo(const Duration(seconds: 11));
    await until('the queue ends', () => !player.music.state.value.isOn);
    expect(
      player.music.state.value,
      isDesktop
          ? isA<PlaybackSlotState$Empty>()
          : isA<PlaybackSlotState$Paused>(),
    );
    expect(player.music.position, Duration.zero);
  });

  testWidgets('what cannot play fails and leaves the sound', (_) async {
    player.play(item('broken', SoundKind.music, key: LocalMedia.garbage));
    await until(
      'it fails',
      () => player.music.state.value is PlaybackSlotState$Failed,
    );
    expect(arbiter.holders, isEmpty);
    debugPrint('${player.music.state.value}');
  });
}

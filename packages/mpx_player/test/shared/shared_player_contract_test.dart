import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

void main() {
  PlaybackItem item(String id, SoundKind kind, String mimeType) => PlaybackItem(
    key: PlaybackItemKey('here', id),
    kind: kind,
    media: MediaKey.remote(id),
    mimeType: mimeType,
  );
  final voices = [
    for (final id in ['a', 'b', 'c'])
      item(id, SoundKind.voiceMessage, 'audio/ogg'),
  ];
  final song = item('song', SoundKind.music, 'audio/mpeg');
  final round = item('round', SoundKind.roundMessage, 'video/mp4');

  group('FakeSharedPlayer', () {
    SharedPlayerContract.run(
      () => SharedPlayerSubject(
        player: FakeSharedPlayer(unplayable: {round.key}),
        voices: voices,
        song: song,
        unplayable: round,
        end: (slot) => (slot as FakePlaybackSlot).end(),
      ),
    );

    test('shows what a test tells it to', () {
      final player = FakeSharedPlayer();
      final state = PlaybackSlotState$Loading(song, speed: 2);
      player.music.show(state);
      expect(player.watch(song.key).value, state);
      expect(player.foremost.value, player.music);
      player.music.show(const PlaybackSlotState$Empty());
      expect(player.foremost.value, isNull);
    });

    test('refuses the next start with what a test says', () {
      final player = FakeSharedPlayer()
        ..refuseNext = PlaybackProblem.callInProgress
        ..play(song);
      expect(player.refusal.value?.problem, PlaybackProblem.callInProgress);
      expect(player.music.state.value.item, isNull);
      player.play(song);
      expect(player.music.state.value.item, song);
    });
  });

  for (final platform in SoundPlatform.values) {
    group('PolicySharedPlayer, ${platform.name}', () {
      SharedPlayerContract.run(() {
        final backend = FakePlayerBackend();
        final transfers = FakeTrackedTransfers();
        for (final voice in voices) {
          transfers.setFile(voice.media, '/${voice.key.id}');
        }
        final sounds = SoundPolicies.of(platform);
        return SharedPlayerSubject(
          player: PolicySharedPlayer(
            backends: PlayerBackends(
              table: PlayerEngineTable.$Desktop,
              backends: {PlayerEngineKind.pcm: backend},
            ),
            arbiter: PolicySoundArbiter(
              policy: sounds,
              hands: FakeSoundHands(),
            ),
            policy: SharedPlayerPolicy.of(platform),
            routes: sounds.routes,
            transfers: transfers,
          ),
          voices: voices,
          song: song,
          unplayable: round,
          end: (slot) => backend
              .latestFor(slot.state.value.item!.media)!
              .advance(backend.duration),
        );
      });
    });
  }
}

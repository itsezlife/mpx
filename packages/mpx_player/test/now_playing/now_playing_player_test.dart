import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

import '../shared/shared_player_bench.dart';

/// The publisher over the shared player itself, under an arbiter.
void main() {
  final song = SharedPlayerBench.musicItem('song');
  final voice = SharedPlayerBench.voiceItem('voice');

  void run(
    void Function(
      SharedPlayerBench bench,
      FakeNowPlayingSurface surface,
      FakeSoundHands hands,
    )
    body,
  ) {
    final sounds = SoundPolicies.of(SoundPlatform.android);
    final hands = FakeSoundHands();
    SharedPlayerBench.run(
      (bench) {
        final surface = FakeNowPlayingSurface();
        final publisher = NowPlayingPublisher(
          player: bench.player,
          surface: surface,
          detailsOf: (item) =>
              ValueNotifier(NowPlayingDetails(title: item.key.id)),
          policy: NowPlayingPolicy.$Android,
          clock: () => bench.async.elapsed,
        );
        bench.settle();
        body(bench, surface, hands);
        publisher.dispose();
      },
      routes: sounds.routes,
      arbiter: () => PolicySoundArbiter(policy: sounds, hands: hands),
    );
  }

  List<String> told(FakeNowPlayingSurface surface) => [
    for (final state in surface.shown)
      switch (state) {
        NowPlayingState$Hidden() => 'hidden',
        NowPlayingState$Shown(:final item, :final status) =>
          '${item.key.id} ${status.name}',
      },
  ];

  test('N-03 a voice over music is told as a voice, never as paused music', () {
    run((bench, surface, hands) {
      bench.start(song);
      surface.shown.clear();
      bench.start(voice);
      expect(told(surface), everyElement(startsWith('voice')));
      expect(told(surface).last, 'voice playing');
      bench.player.voice.close();
      bench.settle();
      expect(told(surface).last, 'song paused');
    });
  });

  test('N-09 nothing is told while a real item plays', () {
    run((bench, surface, hands) {
      final engine = bench.start(song);
      surface.shown.clear();
      for (var second = 0; second < 10; second++) {
        bench.elapse(1000);
        engine.advance(const Duration(seconds: 1));
        bench.settle();
      }
      expect(told(surface), isEmpty);
    });
  });

  test('N-22 a pause from outside stays, also when the sound would come '
      'back', () {
    run((bench, surface, hands) {
      final engine = bench.start(song);
      hands.begin(SoundSystemEvent.lostBriefly);
      bench.settle();
      expect(
        bench.music,
        isA<PlaybackSlotState$Paused>().having(
          (state) => state.comesBack,
          'comes back',
          isTrue,
        ),
      );
      expect(surface.press(const NowPlayingCommand.pause()), isTrue);
      hands.end(SoundSystemEvent.lostBriefly);
      bench
        ..settle()
        ..elapse(5000);
      expect(bench.music, holds<PlaybackSlotState$Paused>(song));
      expect(engine.state.value.playing, isFalse);
      expect(told(surface).last, 'song paused');
    });
  });
}

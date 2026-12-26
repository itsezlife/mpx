import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';

import 'shared_player_bench.dart';

/// Half of what the loudest sample is, so that a test sees whose rule it was.
final class _Half implements PlaybackLevelRule {
  const _Half();

  @override
  Set<SoundKind> get kinds => const {SoundKind.voiceMessage};

  @override
  Duration get every => const Duration(milliseconds: 40);

  @override
  int get samples => 2;

  @override
  PlaybackLevel levelOf(Float32List sound) => PlaybackLevel(sound.first / 2);
}

void main() {
  final a = SharedPlayerBench.voiceItem('a');
  final b = SharedPlayerBench.voiceItem('b');
  final round = SharedPlayerBench.roundItem('round');
  final song = SharedPlayerBench.musicItem('song');
  const policy = SharedPlayerPolicy(level: _Half());
  final sound = Float32List.fromList([1, 0]);

  void nothing() {}

  test('P-51 is read by the rule of the host while somebody listens', () {
    SharedPlayerBench.run((bench) {
      final engine = bench.start(a);
      final level = bench.player.voice.level;
      expect(engine.use.tapsSound, isTrue);
      expect(engine.tap, isNull);
      level.addListener(nothing);
      expect(engine.tap!.every, const Duration(milliseconds: 40));
      expect(engine.tap!.samples, 2);
      engine.sound(sound);
      expect(level.value, const PlaybackLevel(.5));
      level
        ..addListener(nothing)
        ..removeListener(nothing);
      expect(engine.tap, isNotNull);
      level.removeListener(nothing);
      expect(engine.tap, isNull);
      expect(level.value, isNull);
    }, policy: policy);
  });

  test('goes from item to item, and is none while nothing plays', () {
    SharedPlayerBench.run((bench) {
      final level = bench.player.voice.level..addListener(nothing);
      final first = bench.start(a)..sound(sound);
      expect(level.value, const PlaybackLevel(.5));
      bench.player.voice.pause();
      expect(level.value, isNull);
      bench.player.voice.play();
      bench.settle();
      first.sound(sound);
      expect(level.value, const PlaybackLevel(.5));
      final second = bench.start(b);
      expect(level.value, isNull);
      second.sound(sound);
      expect(level.value, const PlaybackLevel(.5));
      bench.player.voice.close();
      expect(level.value, isNull);
    }, policy: policy);
  });

  test('a kind without a level is not tapped, nor is any without a rule', () {
    SharedPlayerBench.run((bench) {
      bench.player.voice.level.addListener(nothing);
      bench.player.music.level.addListener(nothing);
      for (final item in [round, song]) {
        final engine = bench.start(item);
        expect(engine.use.tapsSound, isFalse);
        expect(engine.tap, isNull);
      }
    }, policy: policy);
    SharedPlayerBench.run((bench) {
      bench.player.voice.level.addListener(nothing);
      expect(bench.start(a).use.tapsSound, isFalse);
    }, policy: SharedPlayerPolicy.$Desktop);
  });
}

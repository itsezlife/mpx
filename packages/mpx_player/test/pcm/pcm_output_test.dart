import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/pcm/pcm_player.dart';

const int _second = OggOpusCodec.sampleRate;

Future<void> _wait(int milliseconds) =>
    Future.delayed(Duration(milliseconds: milliseconds));

/// The player over an output that takes the time of a real one and is heard by
/// nobody: when the output runs, and what happens when it does not.
void main() {
  if (!PcmPlayer.hasOutput) {
    test('the PCM path', () {}, skip: 'no output of its own here');
    return;
  }
  final players = <PcmPlayer>[];

  PcmPlayer open({
    int length = _second * 20,
    Duration limit = const Duration(seconds: 3),
    Duration closesAfter = const Duration(milliseconds: 100),
    Duration latency = Duration.zero,
  }) {
    final player = PcmPlayer.open(
      PcmPlayer.drawn(Float32List(length)..fillRange(0, length, .5)),
      output: PcmOutput.silent(
        limit: limit,
        closesAfter: closesAfter,
        latency: latency,
      ),
    );
    players.add(player);
    return player;
  }

  tearDown(() async {
    for (final player in players) {
      await player.dispose();
    }
    players.clear();
  });

  test('the output runs while it plays and a moment longer', () async {
    final player = open();
    await _wait(50);
    expect(player.stats.isOutputRunning, isFalse);
    player.play();
    await _wait(100);
    expect(player.stats.isOutputRunning, isTrue);
    player.pause();
    await _wait(40);
    expect(player.stats.isOutputRunning, isTrue);
    await _wait(200);
    expect(player.stats.isOutputRunning, isFalse);
    player.play();
    await _wait(100);
    expect(player.stats.isOutputRunning, isTrue);
  });

  test('the position goes with the clock between two blocks', () async {
    final player = open()..play();
    await _wait(200);
    final watch = Stopwatch()..start();
    final from = player.position;
    var last = from;
    var moves = 0;
    while (watch.elapsedMilliseconds < 300) {
      final now = player.position;
      expect(now, greaterThanOrEqualTo(last));
      if (now > last) moves++;
      last = now;
      await _wait(1);
    }
    expect(
      (last - from) / _second,
      closeTo(watch.elapsedMicroseconds / 1e6, .015),
    );
    // A block is 10 ms: more than its 30 steps.
    expect(moves, greaterThan(60));
  });

  test('tells when its sound began and when it left', () async {
    final player = open()..play();
    await _wait(100);
    final began = player.stats.soundAt!;
    player.pause();
    await _wait(100);
    final stats = player.stats;
    expect(stats.soundAt, began);
    expect((stats.silentAt! - began).inMilliseconds, inInclusiveRange(60, 160));
  });

  test('ends by itself, then the output rests', () async {
    final player = open(length: 9600)..play();
    expect(await player.events.first, PcmPlayerEvent.ended);
    await _wait(250);
    expect(player.stats.isOutputRunning, isFalse);
    expect(player.position, 9600);
  });

  group('over a device whose sound is long on its way', () {
    const latency = Duration(milliseconds: 300);

    test('the end is told as handed over, and as heard once it was, the '
        'output running until then', () async {
      final player = open(length: 9600, latency: latency)..play();
      final events = StreamIterator(player.events);
      addTearDown(events.cancel);
      expect(await events.moveNext(), isTrue);
      expect(events.current, PcmPlayerEvent.ended);
      expect(PcmPlayer.now, lessThan(player.stats.silentAt!));
      expect(
        await events.moveNext().timeout(const Duration(seconds: 2)),
        isTrue,
      );
      expect(events.current, PcmPlayerEvent.heard);
      expect(PcmPlayer.now, greaterThanOrEqualTo(player.stats.silentAt!));
      expect(player.stats.isOutputRunning, isTrue);
      await _wait(250);
      expect(player.stats.isOutputRunning, isFalse);
    });

    test('sought or played again before that, it is not told', () async {
      for (final plays in [true, false]) {
        final player = open(length: 9600, latency: latency)..play();
        await player.events.first;
        final events = <PcmPlayerEvent>[];
        player.events.listen(events.add);
        player.seek(0);
        if (plays) player.play();
        await _wait(350);
        expect(events, plays ? [PcmPlayerEvent.ended] : isEmpty);
      }
    });
  });

  test(
    'an output that never opens is told, and does not sound later',
    () async {
      final player = open(limit: const Duration(milliseconds: 150))
        ..stallOutput(const Duration(milliseconds: 500));
      final watch = Stopwatch()..start();
      player.play();
      expect(await player.events.first, PcmPlayerEvent.noOutput);
      expect(watch.elapsedMilliseconds, inInclusiveRange(140, 300));
      expect(player.isPlaying, isFalse);
      await _wait(500);
      expect(player.position, 0);
      expect(player.stats.soundAt, isNull);
      // It is there again.
      player.play();
      await _wait(100);
      expect(player.position, greaterThan(0));
    },
  );

  test('a lost output is told and another one goes on', () async {
    final player = open()..play();
    await _wait(100);
    final events = <PcmPlayerEvent>[];
    player.events.listen(events.add);
    player.loseOutput();
    await _wait(100);
    expect(events, [PcmPlayerEvent.outputLost]);
    expect(player.isPlaying, isTrue);
    final at = player.position;
    await _wait(100);
    expect(player.position, greaterThan(at + 2400));
  });

  test('word of a lost output does not reach the one after it', () async {
    final player = open()..play();
    await _wait(100);
    final events = <PcmPlayerEvent>[];
    player.events.listen(events.add);
    // The other one is open before the word of the first is taken.
    player
      ..stallOutput(const Duration(milliseconds: 50))
      ..loseOutput()
      ..setDevice('another');
    await _wait(200);
    expect(events, isEmpty);
    expect(player.stats.isOutputRunning, isTrue);
  });

  test('an output that does not start again is replaced', () async {
    final player = open(closesAfter: const Duration(seconds: 1))..play();
    await _wait(100);
    player.pause();
    await _wait(50);
    player
      ..breakOutput()
      ..play();
    await _wait(100);
    expect(player.isPlaying, isTrue);
    expect(player.stats.isOutputRunning, isTrue);
  });

  test('goes on in a new output after the old one fell dead', () async {
    final player = open()..play();
    await _wait(100);
    player.breakOutput();
    await _wait(50);
    final at = player.position;
    await _wait(50);
    expect(player.position, at);
    player.reopenOutput();
    await _wait(100);
    expect(player.position, greaterThan(at + 2400));
    expect(player.isPlaying, isTrue);
  });

  test('a new output for one that stands opens as it plays', () async {
    final player = open()..play();
    await _wait(50);
    player.pause();
    await _wait(250);
    player.reopenOutput();
    await _wait(50);
    expect(player.stats.isOutputRunning, isFalse);
    player.play();
    await _wait(100);
    expect(player.stats.isOutputRunning, isTrue);
  });

  test('a release returns once the output stands', () async {
    final player = open()..play();
    await _wait(100);
    player.release();
    expect(player.stats.isOutputRunning, isFalse);
    expect(player.isPlaying, isFalse);
  });

  test('a release does not wait for an output that hangs', () async {
    final player = open(limit: const Duration(milliseconds: 100))
      ..stallOutput(const Duration(seconds: 1));
    final watch = Stopwatch()..start();
    player.release();
    expect(watch.elapsedMilliseconds, lessThan(400));
  });

  test('is disposed while its output hangs', () async {
    final player = open()
      ..play()
      ..stallOutput(const Duration(milliseconds: 300));
    final watch = Stopwatch()..start();
    await player.dispose();
    expect(watch.elapsedMilliseconds, lessThan(100));
    await _wait(500);
  });

  test('a release lets the sound fall before the output stops', () async {
    for (var i = 0; i < 5; i++) {
      final player = open()..play();
      await _wait(100);
      player.release();
      final PcmPlayerStats(:silentAt, :outputAt) = player.stats;
      // Silence went out behind the last sound.
      expect(outputAt! - silentAt!, greaterThan(Duration.zero));
    }
  });
}

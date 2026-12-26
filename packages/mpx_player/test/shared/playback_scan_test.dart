import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_player/mpx_player.dart';

import 'shared_player_bench.dart';

/// Holding "next" and "previous", by the scan rows of the queue's table.
void main() {
  final song = SharedPlayerBench.musicItem('song');
  final android = PlaybackQueuePolicy.$Android.music.scan!;
  final ios = PlaybackQueuePolicy.$IOS.music.scan!;
  const thirty = Duration(seconds: 30);

  void row(String name, void Function(SharedPlayerBench bench) body) =>
      test(name, () => SharedPlayerBench.run(body));

  row('a short press is a tap, and moves nothing', (bench) {
    final engine = bench.start(song);
    final scan = PlaybackScan(bench.player.music, android, isForward: true);
    bench.elapse(299);
    expect(scan.hasStarted, isFalse);
    expect(scan.end(), isFalse);
    bench.elapse(5000);
    expect(engine.state.value.speed, 1);
  });

  for (final (name, rule, speeds) in [
    ('Android', android, [4, 7, 13]),
    ('iOS', ios, [4, 8, 16]),
  ]) {
    row('forward by steps, then the speed chosen, $name', (bench) {
      final engine = bench.start(song);
      bench.player.music.setSpeed(1.5);
      final scan = PlaybackScan(bench.player.music, rule, isForward: true);
      bench.elapse(300);
      expect(scan.hasStarted, isTrue);
      expect(engine.state.value.speed, speeds[0]);
      bench.elapse(2000);
      expect(engine.state.value.speed, speeds[1]);
      bench.elapse(2000);
      expect(engine.state.value.speed, speeds[2]);
      bench.elapse(20000);
      expect(engine.state.value.speed, speeds[2]);
      expect(bench.music.speed, 1.5);
      expect(scan.end(), isTrue);
      expect(engine.state.value.speed, 1.5);
      expect(bench.music, holds<PlaybackSlotState$Playing>(song));
    });
  }

  row('back by steps, silent, a move each time', (bench) {
    final engine = bench.start(song);
    bench.player.music.seekTo(thirty);
    final scan = PlaybackScan(bench.player.music, android, isForward: false);
    bench.elapse(300);
    expect(engine.state.value.playing, isFalse);
    expect(bench.player.music.position, thirty);
    bench.elapse(200);
    expect(bench.player.music.position, const Duration(milliseconds: 29400));
    bench.elapse(1800);
    // Two seconds at three times: 24 s; then at six.
    expect(bench.player.music.position, const Duration(seconds: 24));
    bench.elapse(1000);
    expect(bench.player.music.position, const Duration(seconds: 18));
    expect(bench.music, holds<PlaybackSlotState$Playing>(song));
    expect(scan.end(), isTrue);
    expect(engine.state.value.playing, isTrue);
    bench.elapse(2000);
    expect(bench.player.music.position, const Duration(seconds: 18));
  });

  row('back by the steps of iOS', (bench) {
    bench.start(song);
    bench.player.music.seekTo(thirty);
    final scan = PlaybackScan(bench.player.music, ios, isForward: false);
    bench.elapse(400);
    expect(bench.player.music.position, const Duration(milliseconds: 29200));
    scan.end();
  });

  row('back stands at the beginning', (bench) {
    bench.start(song);
    bench.player.music.seekTo(const Duration(seconds: 1));
    final scan = PlaybackScan(bench.player.music, android, isForward: false);
    bench.elapse(3000);
    expect(bench.player.music.position, Duration.zero);
    expect(bench.music, holds<PlaybackSlotState$Playing>(song));
    scan.end();
  });

  row('ends with its item', (bench) {
    bench.start(song);
    final scan = PlaybackScan(bench.player.music, android, isForward: true);
    bench.elapse(1000);
    final other = SharedPlayerBench.musicItem('other');
    final engine = bench.start(other);
    bench.elapse(5000);
    expect(engine.state.value.speed, 1);
    expect(scan.end(), isTrue);
    expect(engine.state.value.speed, 1);
  });

  row('a paused item does not run', (bench) {
    final engine = bench.start(song);
    bench.player.music
      ..seekTo(thirty)
      ..pause();
    final scan = PlaybackScan(bench.player.music, android, isForward: false);
    bench.elapse(3000);
    expect(bench.player.music.position, thirty);
    scan.end();
    expect(engine.state.value.playing, isFalse);
  });

  row('ended twice is ended once', (bench) {
    final engine = bench.start(song);
    final scan = PlaybackScan(bench.player.music, android, isForward: true);
    bench.elapse(1000);
    scan.end();
    bench.player.music.scan(2);
    scan.end();
    expect(engine.state.value.speed, 2);
  });
}

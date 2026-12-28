import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';

import 'shared_player_bench.dart';

/// What was heard of an item: one case per row of the memory table.
void main() {
  final a = SharedPlayerBench.musicItem('a');
  final b = SharedPlayerBench.musicItem('b');

  Duration seconds(int count) => Duration(seconds: count);
  PlayerTimeRange range(int from, int to) =>
      PlayerTimeRange(seconds(from), seconds(to));

  void row(
    String name,
    void Function(SharedPlayerBench bench, PlaybackSlot slot) body,
  ) => test(
    name,
    () => SharedPlayerBench.run((bench) => body(bench, bench.player.music)),
  );

  row('R-20, R-24 a play that is closed', (bench, slot) {
    bench.start(a).advance(seconds(10));
    expect(bench.heard.reports, isEmpty);
    slot.close();
    expect(bench.heard.reports, [
      PlaybackHeard(a, [range(0, 10)]),
    ]);
  });

  row('R-21 a play with two seeks is the three ranges heard', (bench, slot) {
    final engine = bench.start(a)..advance(seconds(10));
    slot.seekTo(seconds(40));
    engine.advance(seconds(5));
    slot.seekTo(seconds(20));
    engine.advance(seconds(8));
    slot.close();
    expect(bench.heard.reports.single.ranges, [
      range(0, 10),
      range(40, 45),
      range(20, 28),
    ]);
  });

  row('R-21 a seek while paused is no range', (bench, slot) {
    final engine = bench.start(a)..advance(seconds(10));
    slot
      ..pause()
      ..seekTo(seconds(30))
      ..seekTo(seconds(50))
      ..play();
    engine.advance(seconds(4));
    slot.close();
    expect(bench.heard.reports.single.ranges, [range(0, 10), range(50, 54)]);
  });

  row('R-22 a pause and a stall', (bench, slot) {
    final engine = bench.start(a)..advance(seconds(10));
    slot.pause();
    bench.elapse(5000);
    slot.play();
    engine
      ..advance(seconds(5))
      ..stall()
      ..resume()
      ..advance(seconds(5));
    slot.close();
    expect(bench.heard.reports.single.ranges, [
      range(0, 10),
      range(10, 15),
      range(15, 20),
    ]);
  });

  row('R-22 a verdict that silences it', (bench, slot) {
    final engine = bench.start(a)..advance(seconds(10));
    bench.sound.last.give(
      const SoundVerdict.pause(after: SoundAfter.comesBackPlaying),
    );
    engine.advance(seconds(5));
    slot.close();
    expect(bench.heard.reports.single.ranges, [range(0, 10)]);
  });

  row('R-22 a finger that holds the position', (bench, slot) {
    final engine = bench.start(a)..advance(seconds(10));
    slot
      ..holdPosition(pauses: true)
      ..seekTo(seconds(30))
      ..seekTo(seconds(35))
      ..releasePosition();
    engine.advance(seconds(5));
    slot.close();
    expect(bench.heard.reports.single.ranges, [range(0, 10), range(35, 40)]);
  });

  row('R-23 a scan is not heard', (bench, slot) {
    final engine = bench.start(a)..advance(seconds(10));
    slot.scan(4);
    engine.advance(seconds(5));
    slot.scan(null);
    engine.advance(seconds(5));
    slot.close();
    expect(bench.heard.reports.single.ranges, [range(0, 10), range(30, 35)]);
  });

  row('R-24 the end, the next, and the end of the queue', (bench, slot) {
    bench.start(a, queue: PlaybackList([a, b])).advance(seconds(60));
    bench.settle();
    expect(bench.heard.reports, [
      PlaybackHeard(a, [range(0, 60)]),
    ]);
    bench.engineOf(b).advance(seconds(20));
    slot.previous();
    bench.settle();
    expect(bench.heard.reports.last, PlaybackHeard(b, [range(0, 20)]));
    expect(bench.heard.reports, hasLength(2));
  });

  row('R-24 a repeat is another play', (bench, slot) {
    slot.setRepeat(PlaybackRepeat.one);
    final engine = bench.start(a)..advance(seconds(60));
    bench.settle();
    expect(bench.heard.reports, hasLength(1));
    engine.advance(seconds(10));
    slot.close();
    expect(bench.heard.reports.last.ranges, [range(0, 10)]);
  });

  row('R-24 at its own time, however fast', (bench, slot) {
    slot.setSpeed(2);
    bench.start(a).advance(seconds(10));
    slot.close();
    expect(bench.heard.reports.single.ranges, [range(0, 20)]);
  });

  row('R-24 also when the player goes', (bench, slot) {
    bench.start(a).advance(seconds(10));
    bench.player.dispose();
    expect(bench.heard.reports.single.ranges, [range(0, 10)]);
  });

  row('R-25 silent for a minute', (bench, slot) {
    final engine = bench.start(a)..advance(seconds(10));
    slot.pause();
    bench.elapse(59999);
    expect(bench.heard.reports, isEmpty);
    bench.elapse(1);
    expect(bench.heard.reports.single.ranges, [range(0, 10)]);
    bench.elapse(120000);
    slot.play();
    engine.advance(seconds(5));
    slot.close();
    expect(bench.heard.reports, hasLength(2));
    expect(bench.heard.reports.last.ranges, [range(10, 15)]);
  });

  row('R-25 less than a minute is one play', (bench, slot) {
    final engine = bench.start(a)..advance(seconds(10));
    slot.pause();
    bench.elapse(59000);
    slot.play();
    engine.advance(seconds(5));
    bench.elapse(59000);
    slot.close();
    expect(bench.heard.reports.single.ranges, [range(0, 10), range(10, 15)]);
  });

  row('R-26 under three seconds is nothing', (bench, slot) {
    bench.start(a).advance(const Duration(milliseconds: 2999));
    slot.close();
    expect(bench.heard.reports, isEmpty);
  });

  row('R-26 the same two seconds twice are two', (bench, slot) {
    final engine = bench.start(a)..advance(seconds(2));
    slot.seekTo(Duration.zero);
    engine.advance(seconds(2));
    slot.close();
    expect(bench.heard.reports, isEmpty);
  });

  row('R-26 too little counts on past a silence', (bench, slot) {
    final engine = bench.start(a)..advance(seconds(2));
    slot.pause();
    bench.elapse(60000);
    expect(bench.heard.reports, isEmpty);
    slot.play();
    engine.advance(seconds(2));
    slot.close();
    expect(bench.heard.reports.single.ranges, [range(0, 2), range(2, 4)]);
  });
}

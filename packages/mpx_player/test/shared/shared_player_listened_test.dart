import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';

import 'shared_player_bench.dart';

/// What a player tells its listened sink, by the table of its moments.
void main() {
  const asked = PlaybackMoment.asked;
  const playing = PlaybackMoment.playing;
  const progressed = PlaybackMoment.progressed;
  final a = SharedPlayerBench.voiceItem('a');
  final b = SharedPlayerBench.voiceItem('b');
  final whole = SharedPlayerBench.voiceItem('whole', needsWhole: true);
  const second = Duration(seconds: 1);

  void row(String name, void Function(SharedPlayerBench bench) body) =>
      test(name, () => SharedPlayerBench.run(body));

  row('asked at once, playing as it sounds, progressed as it moves', (bench) {
    bench.player.play(a);
    expect(bench.moments, [('a', asked)]);
    bench.settle();
    expect(bench.moments, [('a', asked), ('a', playing)]);
    bench.engineOf(a).advance(second);
    bench.elapse(1000);
    expect(bench.moments, [('a', asked), ('a', playing), ('a', progressed)]);
  });

  row('asked before its download', (bench) {
    bench.player.play(whole);
    bench.settle();
    expect(bench.moments, [('whole', asked)]);
  });

  row('not on a start refused at once', (bench) {
    bench.sound.refuseNext = SoundRefusal.callInProgress;
    bench.player.play(a);
    expect(bench.moments, isEmpty);
  });

  row('once: not after a pause, a stall, a repeat', (bench) {
    bench.player.voice.setRepeat(PlaybackRepeat.one);
    final engine = bench.start(a)..advance(second);
    bench.elapse(1000);
    final told = [...bench.moments];
    expect(told, hasLength(3));
    bench.player.voice
      ..pause()
      ..play();
    engine
      ..stall()
      ..resume()
      ..advance(SharedPlayerBench.length);
    bench.settle();
    engine.advance(second);
    bench.elapse(1000);
    expect(bench.moments, told);
  });

  row('not on a new try after a failure', (bench) {
    bench.start(a).fail('broken');
    bench.start(a);
    expect(bench.moments, [('a', asked), ('a', playing)]);
  });

  row('a seek is no progress', (bench) {
    bench.start(a);
    bench.player.voice.seekTo(second * 5);
    bench.elapse(1000);
    expect(bench.moments, [('a', asked), ('a', playing)]);
  });

  row('each item of a queue, and an item that comes back', (bench) {
    bench
        .start(a, queue: PlaybackList([a, b]))
        .advance(SharedPlayerBench.length);
    bench.settle();
    bench.start(a);
    expect(
      [
        for (final (id, moment) in bench.moments)
          if (moment == playing) id,
      ],
      ['a', 'b', 'a'],
    );
    expect(
      [
        for (final (id, moment) in bench.moments)
          if (id == 'a') moment,
      ],
      [asked, playing, progressed, asked, playing],
    );
  });

  row('a new try still tells what the first did not reach', (bench) {
    bench.start(a).fail('broken');
    bench.start(a).advance(second);
    bench.elapse(1000);
    expect(bench.moments, [('a', asked), ('a', playing), ('a', progressed)]);
  });
}

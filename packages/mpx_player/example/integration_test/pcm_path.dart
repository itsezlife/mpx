import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_opus/mpx_opus.dart';
import 'package:mpx_player/src/pcm/pcm_player.dart';

/// Measures the PCM path on this device, with a real voice file through the
/// codec, the stretch and the system's output, which runs muted.
final class PcmPathMeasurement {
  PcmPathMeasurement._(this._long, this._output);

  /// Prepares [file], repeated to more than [atLeast].
  static Future<PcmPathMeasurement> of(
    Uint8List file, {
    Duration atLeast = const Duration(minutes: 3),
    PcmOutput output = const PcmOutput(isMuted: true),
  }) async {
    final decoder = await codec.openDecoder(file);
    final times = (atLeast.inSeconds * _rate / decoder.length).ceil() + 1;
    await decoder.close();
    return PcmPathMeasurement._(
      await codec.join(List.filled(times, file)),
      output,
    );
  }

  /// The voice bundled with this example.
  static Future<Uint8List> bundled() async =>
      Uint8List.sublistView(await rootBundle.load('assets/take.ogg'));

  /// What reads the files.
  static final LibopusCodec codec = LibopusCodec();

  /// The speeds the platforms offer for a voice.
  static const List<double> speeds = [1, 1.2, 1.5, 2, 2.5];

  static const int _rate = OggOpusCodec.sampleRate;

  final Uint8List _long;
  final PcmOutput _output;

  PcmPlayer _open() => PcmPlayer.open(codec.openNative(_long), output: _output);

  static Future<void> _wait(int milliseconds) =>
      Future.delayed(Duration(milliseconds: milliseconds));

  /// How long after [since] the first sample left the device.
  static Future<Duration> _sound(PcmPlayer player, Duration since) async {
    final limit = Stopwatch()..start();
    while (limit.elapsed < const Duration(seconds: 5)) {
      if (player.stats.soundAt case final at? when at > since) {
        return at - since;
      }
      await _wait(1);
    }
    throw StateError('nothing left the device in 5 s');
  }

  /// From a call to what is heard of it: starts, pauses, seeks and changes of
  /// speed, [times] of each.
  Future<List<SoundFigure>> latencies({int times = 20}) async {
    final cold = <Duration>[];
    final rested = <Duration>[];
    final running = <Duration>[];
    final paused = <Duration>[];
    final sought = <Duration>[];
    final soughtReady = <Duration>[];
    final changed = <Duration>[];
    for (var i = 0; i < times; i++) {
      final since = PcmPlayer.now;
      final player = _open()..play();
      cold.add(await _sound(player, since));
      await player.dispose();
      await _wait(100);
    }
    final random = math.Random(3);
    final player = _open();
    for (var i = 0; i < times; i++) {
      player.setSpeed(speeds[i % speeds.length]);
      await _wait(700);
      if (player.stats.isOutputRunning) throw StateError('it did not rest');
      var since = PcmPlayer.now;
      player.play();
      rested.add(await _sound(player, since));
      await _wait(50 + random.nextInt(20));
      since = PcmPlayer.now;
      player.pause();
      await _wait(150);
      paused.add(player.stats.silentAt! - since);
      since = PcmPlayer.now;
      player.play();
      running.add(await _sound(player, since));
      await _wait(50);
      since = PcmPlayer.now;
      player.seek(random.nextInt(player.length));
      sought.add(await _sound(player, since));
      soughtReady.add(player.stats.readyIn);
      player.setSpeed(speeds[(i + 1) % speeds.length]);
      await _wait(50);
      changed.add(player.stats.readyIn);
      player.pause();
    }
    await player.dispose();
    return [
      SoundFigure('open and play: first sound', cold),
      SoundFigure('play, output at rest: first sound', rested),
      SoundFigure('play, output running: first sound', running),
      SoundFigure('pause: last sound', paused),
      SoundFigure('seek while playing: first sound from there', sought),
      SoundFigure('seek: sound from there ready', soughtReady),
      SoundFigure('change of speed: sound ready', changed),
    ];
  }

  /// Plays for [time] at [speed] and holds the position to the output's clock
  /// and that to the device's.
  Future<PcmRun> run(double speed, Duration time) async {
    final player = _open()
      ..setSpeed(speed)
      ..play();
    await _wait(1000);
    // Compiled by their first call, which would lie between the two readings.
    var before = player.stats;
    var at = PcmPlayer.now;
    var from = player.position;
    before = player.stats;
    at = PcmPlayer.now;
    from = player.position;
    await Future<void>.delayed(time);
    final position = player.position;
    final elapsed = PcmPlayer.now - at;
    final after = player.stats;
    await player.dispose();
    // Frames the output took a second of the device's clock.
    final rate =
        (after.outputFrames - before.outputFrames) /
        ((after.outputAt! - before.outputAt!).inMicroseconds / 1e6);
    final byOutput = elapsed.inMicroseconds * rate / _rate;
    return PcmRun(
      speed: speed,
      underruns: after.underruns,
      drift: Duration(
        microseconds: ((position - from) / speed / _rate * 1e6 - byOutput)
            .round(),
      ),
      clock: (rate / _rate - 1) * 1e6,
      making:
          (after.making - before.making).inMicroseconds /
          elapsed.inMicroseconds,
      taking:
          (after.taking - before.taking).inMicroseconds /
          elapsed.inMicroseconds,
    );
  }

  /// How often the output lacked samples in [time] at the fastest speed while
  /// [isolates] others and this one do nothing but work.
  Future<int> underLoad(Duration time, {int isolates = 8}) async {
    final player = _open()
      ..setSpeed(speeds.last)
      ..play();
    await _wait(500);
    // Each stops by itself: endless ones hold every worker of the runtime, and
    // nothing gets to end them.
    final workers = [
      for (var i = 0; i < isolates; i++) Isolate.run(() => _work(time)),
    ];
    final watch = Stopwatch()..start();
    while (watch.elapsed < time) {
      final block = Stopwatch()..start();
      while (block.elapsedMilliseconds < 300) {}
      await _wait(1);
    }
    final underruns = player.stats.underruns;
    if (!player.isPlaying) throw StateError('it stopped under load');
    await player.dispose();
    await Future.wait(workers);
    return underruns;
  }

  /// What the path makes of [file] at [speed], as a WAV file of 16 bits.
  static Future<Uint8List> rendered(Uint8List file, double speed) async {
    final player = PcmPlayer.pulled(codec.openNative(file))..setSpeed(speed);
    var isOver = false;
    final over = player.events.first.then((_) => isOver = true);
    final frames = (player.length / speed + _rate).round();
    final samples = BytesBuilder(copy: false);
    player.play();
    await _wait(50);
    for (var i = 0; i < frames && !isOver; i += 480) {
      final block = player.pull(480);
      final whole = Int16List(block.length);
      for (var j = 0; j < whole.length; j++) {
        whole[j] = (block[j] * 32767).round().clamp(-32768, 32767);
      }
      samples.add(whole.buffer.asUint8List());
      // Its thread reads ahead for a taker that goes with the clock.
      if (i % 4800 == 0) await _wait(60);
    }
    await over;
    final underruns = player.stats.underruns;
    await player.dispose();
    if (underruns > 0) throw StateError('samples were missing');
    final header = ByteData(44);
    void name(int at, String text) {
      for (var i = 0; i < 4; i++) {
        header.setUint8(at + i, text.codeUnitAt(i));
      }
    }

    const channels = 2;
    name(0, 'RIFF');
    header.setUint32(4, 36 + samples.length, Endian.little);
    name(8, 'WAVE');
    name(12, 'fmt ');
    header
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little)
      ..setUint16(22, channels, Endian.little)
      ..setUint32(24, _rate, Endian.little)
      ..setUint32(28, _rate * channels * 2, Endian.little)
      ..setUint16(32, channels * 2, Endian.little)
      ..setUint16(34, 16, Endian.little);
    name(36, 'data');
    header.setUint32(40, samples.length, Endian.little);
    return (BytesBuilder()
          ..add(header.buffer.asUint8List())
          ..add(samples.takeBytes()))
        .takeBytes();
  }

  /// Plays on [device], calls [take] to take it away, and says how long the
  /// position stood before it went on in the default one.
  Future<Duration> loss(String? device, void Function(PcmPlayer) take) async {
    final player = PcmPlayer.open(
      codec.openNative(_long),
      output: PcmOutput(device: device, isMuted: true),
    )..play();
    await _wait(1000);
    final lost = player.events.first;
    final since = PcmPlayer.now;
    final from = player.position;
    take(player);
    final event = await lost.timeout(const Duration(seconds: 5));
    if (event != PcmPlayerEvent.outputLost) throw StateError('$event');
    await _wait(2000);
    final played = Duration(
      microseconds: (player.position - from) * 1000000 ~/ _rate,
    );
    final gap = PcmPlayer.now - since - played;
    if (!player.isPlaying) throw StateError('it did not go on');
    await player.dispose();
    return gap;
  }

  /// Plays through the core's sound device layer instead of an output of its
  /// own: from the call until the layer took the first samples, [times] times.
  /// Fails when samples were missing.
  Future<SoundFigure> throughLayer(
    SoundDeviceLayer layer, {
    int times = 20,
  }) async {
    final taken = <Duration>[];
    for (var i = 0; i < times; i++) {
      final player = PcmPlayer.pulled(codec.openNative(_long));
      final since = PcmPlayer.now;
      player.play();
      final source = layer.attach(
        read: PcmPlayer.reader,
        user: player.openTap(),
        gain: 0,
      );
      while (player.position == 0) {
        if (PcmPlayer.now - since > const Duration(seconds: 5)) {
          throw StateError('the layer took nothing');
        }
        await _wait(1);
      }
      taken.add(PcmPlayer.now - since);
      await _wait(300);
      if (player.stats.underruns > 0) throw StateError('samples were missing');
      source.stop();
      await source.ended;
      await player.dispose();
      await _wait(700);
    }
    return SoundFigure('through the device layer: first samples taken', taken);
  }

  static int _work(Duration time) {
    final watch = Stopwatch()..start();
    var x = 1;
    while (watch.elapsed < time) {
      for (var i = 0; i < 1000000; i++) {
        x = (x * 1103515245 + 12345) & 0x7fffffff;
      }
    }
    return x;
  }
}

/// How a minute or so at one speed went.
final class PcmRun {
  /// Creates the numbers.
  const PcmRun({
    required this.speed,
    required this.underruns,
    required this.drift,
    required this.clock,
    required this.making,
    required this.taking,
  });

  /// The speed.
  final double speed;

  /// How often samples were missing.
  final int underruns;

  /// How far the position ran ahead of the output's clock.
  final Duration drift;

  /// How much faster the output's clock is than the device's, in millionths.
  final double clock;

  /// The share of one core that reading and stretching took.
  final double making;

  /// The share of its time the output's thread was in the player.
  final double taking;

  /// A row of a table with [header].
  @override
  String toString() =>
      '| $speed | $underruns | '
      '${(drift.inMicroseconds / 1000).toStringAsFixed(2)} | '
      '${clock.toStringAsFixed(0)} | '
      '${(making * 100).toStringAsFixed(2)} | '
      '${(taking * 100).toStringAsFixed(3)} |';

  /// The head of the table.
  static const String header =
      '| speed | underruns | drift, ms | output clock, ppm | making, % of a '
      'core | taking, % |\n| --- | --- | --- | --- | --- | --- |';
}

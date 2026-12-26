import 'dart:async';
import 'dart:developer';

import 'package:mpx_core/src/sound/policy_sound_arbiter.dart';
import 'package:mpx_core/src/sound/sound_arbiter.dart';
import 'package:mpx_core/src/sound/sound_claim.dart';
import 'package:mpx_core/src/sound/sound_hands.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';
import 'package:mpx_core/src/sound/sound_policy.dart';
import 'package:mpx_core/src/sound/sound_verdict.dart';
import 'package:mpx_core/src/sound/testing/sound_probe.dart';

/// How busy the UI isolate is while something is measured. A verdict is
/// decided there, so it waits for whatever runs.
enum SoundLoad {
  /// Nothing else runs.
  idle,

  /// Every frame of 60 a second takes 12 ms, as in a heavy scroll.
  busyFrames,

  /// Every frame takes 50 ms.
  slowFrames,

  /// One block of 300 ms the event falls into.
  hitch,
}

/// Measures the arbiter's way from a system event to a silent player, and
/// what stands around it, over a [SoundProbe] on a device.
final class SoundMeasurement {
  /// Creates a measurement under [policy], each thing measured [times] times.
  SoundMeasurement({
    required this.probe,
    required SoundPolicy policy,
    this.times = 40,
  }) : _arbiter = PolicySoundArbiter(policy: policy, hands: probe);

  /// What it measures with.
  final SoundProbe probe;

  /// How often each thing is measured.
  final int times;

  final PolicySoundArbiter _arbiter;

  static const List<SoundSystemEvent> _events = [
    SoundSystemEvent.interruption,
    SoundSystemEvent.outputGone,
  ];

  /// Everything the platform can tell without a hand on the device. It takes
  /// minutes: [onStep] is told before each step, counted from 1, and how many
  /// there are.
  Future<SoundReport> run({void Function(int step, int of)? onStep}) async {
    // Beside the trips: the platform, the samples and the rest.
    final steps = _events.length * SoundLoad.values.length * 2 + 3;
    var step = 0;
    void next() => onStep?.call(++step, steps);

    next();
    final platform = await probe.platform();
    final figures = [...platform.figures];
    for (final event in _events) {
      for (final load in SoundLoad.values) {
        for (final natively in [true, false]) {
          next();
          figures.addAll(
            await trips(event: event, natively: natively, load: load),
          );
        }
      }
    }
    next();
    figures.addAll(await samples());
    next();
    figures.addAll(await rest());
    return SoundReport(facts: platform.facts, figures: figures);
  }

  /// Gives the platform's sound back.
  Future<void> dispose() => _arbiter.dispose();

  /// How long after [event] the pause reached the player, and how long after
  /// it the last sound left.
  Future<List<SoundFigure>> trips({
    required SoundSystemEvent event,
    required bool natively,
    required SoundLoad load,
  }) async {
    final done = <SoundTrip>[];
    for (var i = 0; i < times; i++) {
      final trip = await _trip(
        load,
        () => probe.provoke(
          event,
          natively: natively,
          // The event falls anywhere in a frame.
          after: Duration(milliseconds: 60 + i * 7 % 53),
        ),
      );
      done.add(trip!);
    }
    final way = natively ? 'native' : 'verdict';
    return [
      SoundFigure('${event.name}, ${load.name}, $way: paused', [
        for (final trip in done) trip.paused,
      ]),
      SoundFigure('${event.name}, ${load.name}, $way: last sound', [
        for (final trip in done) trip.silent,
      ]),
    ];
  }

  /// Waits [limit] for a real [event] made by hand and measures it by the
  /// verdict. Null when none came.
  Future<SoundTrip?> realTrip(SoundSystemEvent event, Duration limit) =>
      _trip(SoundLoad.idle, () => probe.provoke(event, waits: limit));

  Future<SoundTrip?> _trip(
    SoundLoad load,
    Future<SoundTrip?> Function() provoke,
  ) async {
    final player = await _play(SoundKind.music);
    final work = _work(load);
    try {
      return await provoke();
    } finally {
      work?.cancel();
      player.dispose();
    }
  }

  /// Files [kind] as a player would and starts the tone once it may.
  Future<SoundHandle> _play(SoundKind kind) async {
    final started = Completer<void>();
    late final SoundHandle handle;
    void obey(SoundVerdict verdict) {
      switch (verdict) {
        case SoundVerdict$GoOn(playing: true):
          if (!started.isCompleted) started.complete();
        case SoundVerdict$Pause() || SoundVerdict$Stop():
          unawaited(probe.pause());
          handle.answer(SoundAnswer.done);
        case SoundVerdict$Refused(:final reason):
          started.completeError(StateError('refused: ${reason.name}'));
        case SoundVerdict$GoOn() ||
            SoundVerdict$GoOnAtLevel() ||
            SoundVerdict$Wait():
          break;
      }
    }

    handle = _arbiter.file(SoundClaim(kind), onVerdict: obey);
    obey(handle.verdict);
    await started.future;
    await probe.play();
    return handle;
  }

  static Timer? _work(SoundLoad load) => switch (load) {
    SoundLoad.idle => null,
    SoundLoad.busyFrames => _blocks(16, 12),
    SoundLoad.slowFrames => _blocks(50, 48),
    SoundLoad.hitch => Timer(
      const Duration(milliseconds: 50),
      () => _block(const Duration(milliseconds: 300)),
    ),
  };

  static Timer _blocks(int every, int milliseconds) => Timer.periodic(
    Duration(milliseconds: every),
    (_) => _block(Duration(milliseconds: milliseconds)),
  );

  static void _block(Duration time) {
    final watch = Stopwatch()..start();
    while (watch.elapsed < time) {}
  }

  /// How long after the call a short sample is out: at rest and beside
  /// music, with the arbiter asked first and without.
  Future<List<SoundFigure>> samples() async {
    await probe.compareClocks();
    final figures = <SoundFigure>[];
    for (final besideMusic in [false, true]) {
      final music = besideMusic ? await _play(SoundKind.music) : null;
      for (final asks in [false, true]) {
        figures.add(
          SoundFigure(
            'sample ${besideMusic ? 'beside music' : 'at rest'}, '
            '${asks ? 'arbiter asked' : 'not asked'}: first sound',
            [for (var i = 0; i < times; i++) await _sample(asks: asks)],
          ),
        );
      }
      music?.dispose();
      if (besideMusic) await probe.pause();
    }
    return figures;
  }

  Future<Duration> _sample({required bool asks}) async {
    final askedAt = Timeline.now;
    if (!asks) return probe.sample(askedAt: askedAt);
    final handle = _arbiter.file(const SoundClaim(SoundKind.shortSound));
    if (handle.verdict is! SoundVerdict$GoOn) {
      throw StateError('a sample was not let through: ${handle.verdict}');
    }
    final latency = await probe.sample(askedAt: askedAt);
    handle.dispose();
    return latency;
  }

  /// How long after the last holder left the platform rests, how long its
  /// calls take, and a sample while it still holds and once it rests.
  Future<List<SoundFigure>> rest() async {
    await probe.compareClocks();
    final asked = <Duration>[];
    final took = <Duration>[];
    final before = <Duration>[];
    final after = <Duration>[];
    for (var i = 0; i < 5; i++) {
      final player = await _play(SoundKind.music);
      await probe.pause();
      final rested = Completer<Duration>();
      probe.onApplied = (decision, took) {
        if (decision is SoundDecision$Rest) rested.complete(took);
      };
      final since = Stopwatch()..start();
      player.dispose();
      before.add(await _sample(asks: true));
      final calls = await rested.future.timeout(const Duration(seconds: 5));
      asked.add(since.elapsed - calls);
      took.add(calls);
      probe.onApplied = null;
      after.add(await _sample(asks: true));
    }
    return [
      SoundFigure('release to the resting state asked for', asked),
      SoundFigure("the resting state: the platform's calls", took),
      SoundFigure('sample before the resting state: first sound', before),
      SoundFigure('sample in the resting state: first sound', after),
    ];
  }
}

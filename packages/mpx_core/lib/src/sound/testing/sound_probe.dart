import 'dart:async';
import 'dart:developer';

import 'package:flutter/services.dart';
import 'package:mpx_core/src/sound/sound_hands.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';

/// Values of one thing measured, with what is read from them.
final class SoundFigure {
  /// Creates a figure of [values], in the order measured. Not empty.
  SoundFigure(this.name, this.values)
    : assert(values.isNotEmpty, '$name was not measured'),
      _sorted = [...values]..sort();

  /// What was measured.
  final String name;

  /// The values, in the order measured.
  final List<Duration> values;

  final List<Duration> _sorted;

  /// Half of the values are no greater.
  Duration get median => _rank(0.5);

  /// 95 of a hundred values are no greater.
  Duration get p95 => _rank(0.95);

  /// The greatest value.
  Duration get worst => _sorted.last;

  Duration _rank(double share) => _sorted[(_sorted.length * share).ceil() - 1];

  static String _ms(Duration value) =>
      (value.inMicroseconds / 1000).toStringAsFixed(2);

  /// A row of [SoundReport]'s table.
  @override
  String toString() =>
      '| $name | ${values.length} | ${_ms(median)} | ${_ms(p95)} '
      '| ${_ms(worst)} |';
}

/// What was measured on one device, as text to keep.
final class SoundReport {
  /// Creates a report.
  const SoundReport({required this.figures, this.facts = const {}});

  /// The numbers.
  final List<SoundFigure> figures;

  /// What is no number: the device, how a call was answered.
  final Map<String, String> facts;

  /// Both as tables.
  @override
  String toString() => [
    for (final MapEntry(:key, :value) in facts.entries) '$key: $value',
    '',
    '| ms | n | median | p95 | worst |',
    '| --- | --- | --- | --- | --- |',
    ...figures,
  ].join('\n');
}

/// How long after a system event a player was silent.
final class SoundTrip {
  /// Creates a trip.
  const SoundTrip({required this.paused, required this.silent});

  /// When the pause reached the player.
  final Duration paused;

  /// When the last frame with sound left the output. Negative when the
  /// system had silenced the player before it told of the event.
  final Duration silent;
}

/// Bare hands to measure with: the platform calls an arbiter's hand makes, a
/// tone that sounds or not, and a clock.
///
/// Its native side is in the example of `mpx_player` alone; nothing of it is
/// in an app. It is no hand to ship: it knows one holder, one category per
/// decision and no route.
final class SoundProbe implements SoundHands {
  /// Creates a probe over [channel].
  SoundProbe({this.channel = const MethodChannel('dev.mpx.sound_probe')}) {
    channel.setMethodCallHandler(_heard);
  }

  /// The channel to the native side.
  final MethodChannel channel;

  final StreamController<SoundSignal> _signals = StreamController.broadcast(
    sync: true,
  );
  bool _disposed = false;

  /// Told each decision once the platform has applied it, and how long the
  /// platform's calls took.
  void Function(SoundDecision decision, Duration took)? onApplied;

  /// Whether the app has a native side.
  Future<bool> get isThere async {
    try {
      return await channel.invokeMethod<int>('now') != null;
    } on MissingPluginException {
      return false;
    }
  }

  /// How far the native clock is ahead of [Timeline.now], in microseconds. The
  /// two may count the time the device slept differently, so the shortest of
  /// some round trips tells; half of it is the error.
  late final Future<int> _ahead = () async {
    var shortest = 1 << 40;
    var ahead = 0;
    for (var i = 0; i < 30; i++) {
      final before = Timeline.now;
      final native = (await channel.invokeMethod<int>('now'))!;
      final trip = Timeline.now - before;
      if (trip >= shortest) continue;
      shortest = trip;
      ahead = native - before - trip ~/ 2;
    }
    return ahead;
  }();

  /// Finds out how the clocks stand, so the first [sample] does not pay for
  /// it.
  Future<void> compareClocks() => _ahead;

  Future<void> _heard(MethodCall call) async {
    if (_disposed) return;
    final event = SoundSystemEvent.values.byName(call.arguments as String);
    _signals.add(switch (call.method) {
      'began' => SoundSignal.began(event),
      'ended' => SoundSignal.ended(event),
      final method => throw MissingPluginException(method),
    });
  }

  @override
  Stream<SoundSignal> get signals => _signals.stream;

  @override
  Future<SoundApplied> apply(SoundDecision decision) async {
    if (_disposed) return SoundApplied.failed;
    final answer = (await channel.invokeMapMethod<String, Object?>(
      'apply',
      switch (decision) {
        SoundDecision$Hold(:final kinds, :final stance, :final input) => {
          'kind': kinds.last.name,
          'stance': stance.name,
          'records': input != null,
        },
        SoundDecision$Rest(:final resting) => {'rest': resting.name},
      },
    ))!;
    if (answer['onMain'] != false) {
      throw StateError('a session call ran on the main thread');
    }
    onApplied?.call(decision, Duration(microseconds: answer['took']! as int));
    return answer['given']! as bool ? SoundApplied.done : SoundApplied.failed;
  }

  /// Starts the tone.
  Future<void> play() => channel.invokeMethod('play');

  /// Pauses the tone: the way down of a verdict.
  Future<void> pause() => channel.invokeMethod('pause');

  /// Makes the platform's side tell of [event] a moment from now, and tells
  /// how it went once the tone is silent.
  ///
  /// [natively] pauses the tone where the event is heard and tells nobody.
  /// With [waits] nothing is made up: it waits that long for the real event
  /// and gives null when none came. [after] moves the moment.
  Future<SoundTrip?> provoke(
    SoundSystemEvent event, {
    bool natively = false,
    Duration after = const Duration(milliseconds: 20),
    Duration? waits,
  }) async {
    final trip = await channel.invokeMapMethod<String, Object?>('provoke', {
      'event': event.name,
      'natively': natively,
      'after': after.inMicroseconds,
      'waits': waits?.inMicroseconds,
    });
    if (trip == null) return null;
    return SoundTrip(
      paused: Duration(microseconds: trip['paused']! as int),
      silent: Duration(microseconds: trip['silent']! as int),
    );
  }

  /// Plays a short sample and tells how long after [askedAt], read from
  /// [Timeline.now], its first frame left the output.
  Future<Duration> sample({required int askedAt}) async => Duration(
    microseconds: (await channel.invokeMethod<int>(
      'sample',
      askedAt + await _ahead,
    ))!,
  );

  /// Measures what needs no Dart: the platform's own calls.
  Future<SoundReport> platform() async {
    final answer = (await channel.invokeMapMethod<String, Object?>(
      'platform',
    ))!;
    return SoundReport(
      facts: (answer['facts']! as Map).cast<String, String>(),
      figures: [
        for (final MapEntry(:key, :value)
            in (answer['figures']! as Map)
                .cast<String, List<Object?>>()
                .entries)
          if (value.isNotEmpty)
            SoundFigure(key, [
              for (final time in value.cast<int>())
                Duration(microseconds: time),
            ]),
        // A platform's map comes in any order.
      ]..sort((a, b) => a.name.compareTo(b.name)),
    );
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _signals.close();
    channel.setMethodCallHandler(null);
    await channel.invokeMethod<void>('dispose');
  }
}

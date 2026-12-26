import 'dart:async';

import 'package:mpx_core/src/sound/sound_hands.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';

/// A [SoundHands] without a platform: it gives the sound to whoever asks and
/// reports what a test tells it to.
final class FakeSoundHands implements SoundReflexHands {
  /// Creates hands that answer [result] at once, or when the test says so
  /// while [holdsAnswers] is true.
  FakeSoundHands({this.result = SoundApplied.done, this.holdsAnswers = false});

  /// How the next [apply] goes.
  SoundApplied result;

  /// How many of the next decisions are refused, whatever [result] says.
  int refusals = 0;

  /// Whether [apply] waits for [answerNext].
  bool holdsAnswers;

  /// Every decision asked for, oldest first.
  final List<SoundDecision> applied = [];

  final List<Completer<SoundApplied>> _held = [];
  final StreamController<SoundSignal> _signals = StreamController.broadcast(
    sync: true,
  );
  final Set<SoundSystemEvent> _lasting = {};
  bool _disposed = false;

  /// What is armed now.
  Map<SoundSystemEvent, Set<int>> armed = const {};

  /// How often [arm] was called.
  int armings = 0;

  /// The outputs an armed event paused.
  final Set<int> pausedOutputs = {};

  /// Whether [dispose] ran.
  bool get isDisposed => _disposed;

  /// The decisions not answered yet.
  int get pending => _held.length;

  @override
  Future<SoundApplied> apply(SoundDecision decision) {
    if (_disposed) return Future.value(SoundApplied.failed);
    applied.add(decision);
    if (refusals > 0) {
      refusals--;
      return Future.value(SoundApplied.failed);
    }
    if (!holdsAnswers) return Future.value(result);
    final answer = Completer<SoundApplied>();
    _held.add(answer);
    return answer.future;
  }

  /// Answers the oldest decision still waiting, with [result] when nothing
  /// else is given.
  void answerNext([SoundApplied? outcome]) =>
      _held.removeAt(0).complete(outcome ?? result);

  @override
  Stream<SoundSignal> get signals => _signals.stream;

  @override
  Future<void> arm(Map<SoundSystemEvent, Set<int>> pauses) async {
    armings++;
    armed = {...pauses};
  }

  /// Reports that [event] happened, or began. A lasting one that goes on
  /// already is not reported twice.
  void begin(SoundSystemEvent event) {
    if (event.isLasting && !_lasting.add(event)) return;
    if (_disposed) return;
    final paused = armed[event] ?? const {};
    pausedOutputs.addAll(paused);
    report(SoundSignal.began(event, paused: paused));
  }

  /// Reports the end of [event], if it goes on.
  void end(SoundSystemEvent event) {
    if (_lasting.remove(event)) report(SoundSignal.ended(event));
  }

  /// Reports the phone at the ear, or away from it.
  void setNear({required bool near}) => report(SoundSignal.near(near: near));

  /// Reports a headset connected, or gone.
  void setHeadset({required bool connected}) =>
      report(SoundSignal.headset(connected: connected));

  /// Reports [signal] as it is.
  void report(SoundSignal signal) {
    if (!_disposed) _signals.add(signal);
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final answer in _held) {
      answer.complete(SoundApplied.failed);
    }
    _held.clear();
    await _signals.close();
  }
}

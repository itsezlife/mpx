import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/sound/sound_arbitration_policy.dart';
import 'package:mpx_core/src/sound/sound_hands.dart';
import 'package:mpx_core/src/sound/sound_holding_policy.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';

/// What a [SoundHands] contract run needs besides the hands.
final class SoundHandsHarness {
  /// Creates a harness around [hands].
  const SoundHandsHarness({
    required this.hands,
    this.begin,
    this.end,
    this.events = const {},
    this.refuseNext,
    this.dispose,
  });

  /// The hands under test.
  final SoundHands hands;

  /// Makes the platform report an event, for those in [events]. Null where a
  /// test cannot provoke any.
  final FutureOr<void> Function(SoundSystemEvent event)? begin;

  /// Makes the platform report the end of a lasting event.
  final FutureOr<void> Function(SoundSystemEvent event)? end;

  /// The events [begin] can provoke here.
  final Set<SoundSystemEvent> events;

  /// Makes the platform refuse the next decision to hold the sound. Null
  /// where a test cannot.
  final FutureOr<void> Function()? refuseNext;

  /// Releases what the harness made besides [hands].
  final FutureOr<void> Function()? dispose;
}

/// The contract every [SoundHands] meets; see its documentation. No test of
/// it makes a sound.
abstract final class SoundHandsContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<SoundHandsHarness> Function() create) {
    group('SoundHands contract', () {
      late SoundHandsHarness harness;
      late List<SoundSignal> heard;
      late StreamSubscription<SoundSignal> subscription;

      const music = SoundDecision.hold(
        kinds: [SoundKind.music],
        stance: SoundStance.take,
      );
      const video = SoundDecision.hold(
        kinds: [SoundKind.videoSound],
        stance: SoundStance.mix,
      );
      const rest = SoundDecision.rest(SoundResting.ambient);

      setUp(() async {
        harness = await create();
        heard = [];
        subscription = harness.hands.signals.listen(heard.add);
      });
      tearDown(() async {
        await subscription.cancel();
        await harness.hands.dispose();
        await harness.dispose?.call();
      });

      test('gives the sound, changes it and rests', () async {
        expect(await harness.hands.apply(music), SoundApplied.done);
        expect(await harness.hands.apply(video), SoundApplied.done);
        expect(await harness.hands.apply(rest), SoundApplied.done);
      });

      test('the decision that already stands is harmless', () async {
        expect(await harness.hands.apply(music), SoundApplied.done);
        expect(await harness.hands.apply(music), SoundApplied.done);
        expect(await harness.hands.apply(rest), SoundApplied.done);
        expect(await harness.hands.apply(rest), SoundApplied.done);
      });

      test('a refused sound is an answer, never an exception, and the next '
          'one may be given', () async {
        final refuseNext = harness.refuseNext;
        if (refuseNext == null) return markTestSkipped('cannot refuse here');
        await refuseNext();
        expect(await harness.hands.apply(music), SoundApplied.failed);
        expect(await harness.hands.apply(music), SoundApplied.done);
      });

      test('reports each event once, and the end of a lasting one', () async {
        final begin = harness.begin;
        if (begin == null) return markTestSkipped('cannot report here');
        for (final event in harness.events) {
          await harness.hands.apply(music);
          heard.clear();
          await begin(event);
          await pumpEventQueue();
          expect(
            heard.where((signal) => signal == SoundSignal.began(event)),
            hasLength(1),
            reason: event.name,
          );
          if (!event.isLasting) continue;
          await harness.end?.call(event);
          await pumpEventQueue();
          expect(
            heard.where((signal) => signal == SoundSignal.ended(event)),
            hasLength(1),
            reason: event.name,
          );
        }
      });

      test('is silent once disposed and gives nothing more', () async {
        await harness.hands.apply(music);
        await harness.hands.dispose();
        await harness.hands.dispose();
        heard.clear();
        for (final event in harness.events) {
          await harness.begin?.call(event);
        }
        await pumpEventQueue();
        expect(heard, isEmpty);
        expect(await harness.hands.apply(music), SoundApplied.failed);
      });
    });
  }
}

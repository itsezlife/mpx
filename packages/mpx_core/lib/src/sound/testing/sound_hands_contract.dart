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
    this.output,
    this.armedEvent = SoundSystemEvent.outputGone,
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

  /// Makes something that sounds and that [SoundReflexHands] can pause, for
  /// hands that are such. Null where a test has none.
  final FutureOr<SoundTestOutput> Function()? output;

  /// The one of [events] that [output] is paused for.
  final SoundSystemEvent armedEvent;

  /// Releases what the harness made besides [hands].
  final FutureOr<void> Function()? dispose;
}

/// Something that sounds, for a contract run.
final class SoundTestOutput {
  /// Creates an output the platform side knows as [id].
  const SoundTestOutput({required this.id, required this.isPaused});

  /// What `SoundReflexHands.arm` takes.
  final int id;

  /// Whether the platform side paused it.
  final FutureOr<bool> Function() isPaused;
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

      group('armed', () {
        late SoundReflexHands hands;
        late SoundTestOutput output;
        late SoundSystemEvent event;

        /// Whether it can run here.
        Future<bool> prepare() async {
          event = harness.armedEvent;
          final made = await harness.output?.call();
          if ((harness.hands, made) case (
            final SoundReflexHands able,
            final made?,
          ) when harness.events.contains(event)) {
            hands = able;
            output = made;
            await hands.apply(music);
            return true;
          }
          markTestSkipped('pauses nothing by itself here');
          return false;
        }

        Future<List<SoundSignal>> provoke(SoundSystemEvent event) async {
          heard.clear();
          await harness.begin!(event);
          await pumpEventQueue();
          final signals = [...heard];
          if (event.isLasting) await harness.end?.call(event);
          await pumpEventQueue();
          return signals;
        }

        test('nothing pauses by itself until it is asked for', () async {
          if (!await prepare()) return;
          expect(await provoke(event), contains(SoundSignal.began(event)));
          expect(await output.isPaused(), isFalse);
        });

        test('its outputs pause before the event is told, and are '
            'named', () async {
          if (!await prepare()) return;
          await hands.arm({
            event: {output.id},
          });
          expect(
            await provoke(event),
            contains(SoundSignal.began(event, paused: {output.id})),
          );
          expect(await output.isPaused(), isTrue);
        });

        test('another event pauses nothing, and arming anew forgets what was '
            'armed', () async {
          if (!await prepare()) return;
          await hands.arm({
            event: {output.id},
          });
          for (final other in harness.events.difference({event})) {
            await provoke(other);
            // One that took the sound for good left nothing to lose.
            await hands.apply(music);
          }
          expect(await output.isPaused(), isFalse);
          await hands.arm(const {});
          expect(await provoke(event), contains(SoundSignal.began(event)));
          expect(await output.isPaused(), isFalse);
        });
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

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/sound/sound_arbiter.dart';
import 'package:mpx_core/src/sound/sound_claim.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';
import 'package:mpx_core/src/sound/sound_verdict.dart';

/// What a [SoundArbiter] contract run needs besides the arbiter.
final class SoundArbiterHarness {
  /// Creates a harness around [arbiter].
  const SoundArbiterHarness({
    required this.arbiter,
    required this.refuseNext,
    this.settle = pumpEventQueue,
    this.dispose,
  });

  /// The arbiter under test. In it a music claim must pause a video's sound.
  final SoundArbiter arbiter;

  /// Makes the next claim be refused with
  /// [SoundRefusal.activationFailed].
  final void Function() refuseNext;

  /// Lets the arbiter's work run.
  final Future<void> Function() settle;

  /// Releases what the harness made.
  final FutureOr<void> Function()? dispose;
}

/// The contract every [SoundArbiter] meets; see its documentation. What the
/// table says is not part of it.
abstract final class SoundArbiterContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<SoundArbiterHarness> Function() create) {
    group('SoundArbiter contract', () {
      late SoundArbiterHarness harness;
      late SoundArbiter arbiter;

      const video = SoundClaim(SoundKind.videoSound);
      const music = SoundClaim(SoundKind.music);
      const recording = SoundClaim(SoundKind.voiceRecording);
      const tick = SoundClaim(SoundKind.shortSound);

      setUp(() async {
        harness = await create();
        arbiter = harness.arbiter;
      });
      tearDown(() async => harness.dispose?.call());

      test('a claim alone goes on and is who sounds now', () async {
        final handle = arbiter.file(music);
        await harness.settle();

        expect(handle.verdict, const SoundVerdict.goOn());
        expect(handle.claim, music);
        expect(arbiter.holders, [music]);

        handle.dispose();
        expect(handle.isOver, isTrue);
        expect(arbiter.holders, isEmpty);
      });

      test('the next claim waits for the displaced one to answer', () async {
        final told = <SoundVerdict>[];
        final first = arbiter.file(video, onVerdict: told.add);
        await harness.settle();
        final second = arbiter.file(music);
        await harness.settle();

        expect(told.last, isA<SoundVerdict$Pause>());
        expect(second.verdict, const SoundVerdict.wait());
        expect(arbiter.holders, [video]);

        first.answer(SoundAnswer.done);
        await harness.settle();
        expect(second.verdict, const SoundVerdict.goOn());
        expect(arbiter.holders, [video, music]);
      });

      test('disposing is an answer too', () async {
        final first = arbiter.file(video);
        await harness.settle();
        final second = arbiter.file(music);
        await harness.settle();

        first.dispose();
        await harness.settle();
        expect(second.verdict, const SoundVerdict.goOn());
        expect(arbiter.holders, [music]);
      });

      test('a refusal is a typed verdict, and the claim is over', () async {
        harness.refuseNext();
        final handle = arbiter.file(music);
        await harness.settle();

        expect(
          handle.verdict,
          const SoundVerdict.refused(SoundRefusal.activationFailed),
        );
        expect(handle.isOver, isTrue);
        expect(arbiter.holders, isEmpty);
        handle
          ..answer(SoundAnswer.done)
          ..dispose();
      });

      test('a holder the platform does not let sound is refused', () async {
        final told = <SoundVerdict>[];
        final handle = arbiter.file(music, onVerdict: told.add);
        await harness.settle();
        told.clear();

        handle.answer(SoundAnswer.refused);
        await harness.settle();

        expect(told, [
          const SoundVerdict.refused(SoundRefusal.activationFailed),
        ]);
        expect(handle.isOver, isTrue);
        expect(arbiter.holders, isEmpty);
      });

      test('a passing claim is no holder and pauses none', () async {
        final told = <SoundVerdict>[];
        arbiter.file(video, onVerdict: told.add);
        await harness.settle();
        told.clear();
        var changes = 0;
        arbiter.addHoldersListener(() => changes++);

        final passing = arbiter.file(tick);
        expect(passing.verdict, const SoundVerdict.goOn());
        await harness.settle();
        passing.dispose();
        await harness.settle();

        expect(changes, 0);
        expect(arbiter.holders, [video]);
        expect(told.whereType<SoundVerdict$Pause>(), isEmpty);
        expect(told.whereType<SoundVerdict$Stop>(), isEmpty);
      });

      test('listeners hear of each change of the holders, once', () async {
        final heard = <List<SoundClaim>>[];
        void listener() => heard.add(arbiter.holders);
        arbiter.addHoldersListener(listener);

        final first = arbiter.file(video);
        await harness.settle();
        first
          ..answer(SoundAnswer.silent)
          ..answer(SoundAnswer.done);
        await harness.settle();
        first
          ..dispose()
          ..dispose();
        await harness.settle();
        arbiter.removeHoldersListener(listener);
        arbiter.file(music);
        await harness.settle();

        expect(heard, [
          [video],
          <SoundClaim>[],
        ]);
      });

      test('says while a holder has the microphone open', () async {
        final heard = <bool>[];
        arbiter.addMicrophoneListener(
          () => heard.add(arbiter.microphoneRecords),
        );
        expect(arbiter.microphoneRecords, isFalse);

        final handle = arbiter.file(recording);
        await harness.settle();
        expect(arbiter.microphoneRecords, isTrue);
        handle.answer(SoundAnswer.silent);
        await harness.settle();
        expect(arbiter.microphoneRecords, isFalse);
        handle.answer(SoundAnswer.done);
        await harness.settle();
        handle.dispose();

        expect(heard, [true, false, true, false]);
      });

      test('nothing is told after a claim is disposed', () async {
        final told = <SoundVerdict>[];
        final handle = arbiter.file(video, onVerdict: told.add);
        handle.dispose();
        arbiter.file(music);
        await harness.settle();

        expect(told, isEmpty);
      });

      test('a participant may answer and file from inside a verdict', () async {
        late final SoundHandle first;
        SoundHandle? again;
        first = arbiter.file(
          video,
          onVerdict: (verdict) {
            if (verdict is! SoundVerdict$Pause) return;
            first.answer(SoundAnswer.done);
            again = arbiter.file(tick);
          },
        );
        await harness.settle();
        final second = arbiter.file(music);
        await harness.settle();

        expect(again?.verdict, const SoundVerdict.goOn());
        expect(second.verdict, const SoundVerdict.goOn());
      });
    });
  }
}

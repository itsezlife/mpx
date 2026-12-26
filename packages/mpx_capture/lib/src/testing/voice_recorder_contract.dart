import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/src/job/capture_job.dart';
import 'package:mpx_capture/src/voice/voice_recorder.dart';
import 'package:mpx_core/mpx_core.dart';

/// What a [VoiceRecorder] contract run needs. A device run leaves out what it
/// cannot do by itself.
final class VoiceRecorderHarness {
  /// Creates a harness.
  const VoiceRecorderHarness({
    required this.recorder,
    required this.outputDirectory,
    required this.record,
    required this.exists,
    this.tolerance = Duration.zero,
    this.refuse,
    this.deny,
    this.loseSound,
    this.loseDevice,
    this.dispose,
  });

  /// The recorder under test; access must already be granted.
  final VoiceRecorder recorder;

  /// An existing, writable directory.
  final String outputDirectory;

  /// Lets the recording hear this much sound.
  final Future<void> Function(Duration time) record;

  /// Whether there is a file at a path.
  final bool Function(String path) exists;

  /// How far a length may be from what was recorded.
  final Duration tolerance;

  /// Makes the arbiter refuse the next claim with this reason.
  final void Function(SoundRefusal reason)? refuse;

  /// Makes the user have said no.
  final void Function()? deny;

  /// Takes the sound from the running recording, as a call does.
  final void Function()? loseSound;

  /// Unplugs the microphone. Completes once the recorder can know of it.
  final FutureOr<void> Function()? loseDevice;

  /// Releases what the harness made.
  final FutureOr<void> Function()? dispose;
}

/// The contract every [VoiceRecorder] meets; see its documentation.
abstract final class VoiceRecorderContract {
  static const Duration _part = Duration(milliseconds: 300);

  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<VoiceRecorderHarness> Function() create) {
    group('VoiceRecorder contract', () {
      late VoiceRecorderHarness harness;
      final recordings = <VoiceRecording>[];
      var outputs = 0;

      setUp(() async => harness = await create());
      tearDown(() async {
        for (final recording in recordings) {
          await recording.cancel();
        }
        recordings.clear();
        await harness.dispose?.call();
      });

      String nextPath() => '${harness.outputDirectory}/voice-${outputs++}.ogg';

      VoiceRecording begin({
        String? path,
        RecordedTake? onto,
        Future<void> Function()? opensAfter,
        void Function(Float32List samples)? onSound,
      }) {
        final recording = harness.recorder.start(
          outputPath: path ?? nextPath(),
          onto: onto,
          opensAfter: opensAfter,
          onSound: onSound,
        );
        recordings.add(recording);
        return recording;
      }

      Future<VoiceRecording> start({RecordedTake? onto}) async {
        final recording = begin(onto: onto);
        await recording.started;
        return recording;
      }

      Matcher lasts(Duration time) => inInclusiveRange(
        (time - harness.tolerance).inMilliseconds,
        (time + harness.tolerance).inMilliseconds,
      );

      RecordedTake takeOf(VoiceOutput output, {RecordTrim? trim}) =>
          RecordedTake(
            path: output.path,
            kind: RecordKind.voice,
            duration: output.duration,
            waveform: output.waveform.peaks,
            trim: trim,
          );

      test('the microphone is allowed, and there is one', () async {
        expect(await harness.recorder.requestPermission(), isTrue);
        expect(await harness.recorder.devices(), isNotEmpty);
      });

      test('a recording is there at once and starts later', () async {
        final recording = begin();
        expect(recording.state.value, const VoiceRecordingState());
        await recording.started;
        expect(recording.state.value.phase, VoiceRecordingPhase.recording);
      });

      test('it is held back until what it opens after is over', () async {
        final over = Completer<void>();
        final recording = begin(opensAfter: () => over.future);
        await pumpEventQueue();
        expect(recording.state.value.phase, VoiceRecordingPhase.starting);
        over.complete();
        await recording.started;
      });

      test('it tells its time and its level, 0 to 1', () async {
        final recording = await start();
        final levels = <double>[];
        recording.state.addListener(
          () => levels.add(recording.state.value.level),
        );
        await harness.record(_part);
        expect(recording.state.value.elapsed.inMilliseconds, lasts(_part));
        expect(levels, isNotEmpty);
        expect(levels, everyElement(inInclusiveRange(0, 1)));
        expect(
          recording.waveform.peaks,
          hasLength(AudioWaveform.standardLength),
        );
      });

      test('stopped, it is a file with its time and its waveform', () async {
        final recording = await start();
        await harness.record(_part);
        final waveform = recording.waveform;
        final output = await recording.stop();
        expect(output.duration.inMilliseconds, lasts(_part));
        expect(output.size, greaterThan(0));
        expect(harness.exists(output.path), isTrue);
        if (harness.tolerance == Duration.zero) {
          expect(output.waveform, waveform);
        }
        expect(await recording.output, output);
        expect(recording.state.value.phase, VoiceRecordingPhase.done);
      });

      test('paused and resumed twice, it is one file of all parts', () async {
        final recording = await start();
        for (var part = 0; part < 3; part++) {
          await harness.record(_part);
          if (part == 2) break;
          await recording.pause();
          expect(recording.state.value.phase, VoiceRecordingPhase.paused);
          expect(recording.state.value.pause, VoicePause.asked);
          expect(recording.state.value.level, 0);
          await recording.resume();
          expect(recording.state.value.phase, VoiceRecordingPhase.recording);
        }
        final output = await recording.stop();
        expect(output.duration.inMilliseconds, lasts(_part * 3));
      });

      test('a paused recording can be finished', () async {
        final recording = await start();
        await harness.record(_part);
        await recording.pause();
        final output = await recording.stop();
        expect(output.duration.inMilliseconds, lasts(_part));
      });

      test('controls out of place do nothing', () async {
        final recording = await start();
        await recording.resume();
        expect(recording.state.value.phase, VoiceRecordingPhase.recording);
        await harness.record(_part);
        await recording.pause();
        await recording.pause();
        final output = await recording.stop();
        await recording.pause();
        await recording.resume();
        await recording.cancel();
        expect(await recording.stop(), output);
        expect(harness.exists(output.path), isTrue);
        expect(recording.state.value.phase, VoiceRecordingPhase.done);
      });

      for (final started in [false, true]) {
        test('cancelled ${started ? 'later' : 'as it starts'}, it leaves '
            'nothing', () async {
          final path = nextPath();
          final recording = begin(path: path);
          if (started) {
            await recording.started;
            await harness.record(_part);
          }
          await recording.cancel();
          await recording.cancel();
          await expectLater(recording.output, throwsA(isA<CaptureCancelled>()));
          if (!started) {
            await expectLater(
              recording.started,
              throwsA(isA<CaptureCancelled>()),
            );
          }
          expect(harness.exists(path), isFalse);
          // And the microphone is free.
          final next = await start();
          await harness.record(_part);
          await next.stop();
        });
      }

      test('stopped before it has started, it is cancelled', () async {
        final recording = begin();
        await expectLater(recording.stop(), throwsA(isA<CaptureCancelled>()));
      });

      test('one right after another gets the microphone', () async {
        unawaited(begin().cancel());
        final recording = await start();
        await harness.record(_part);
        final output = await recording.stop();
        expect(output.duration.inMilliseconds, lasts(_part));
      });

      test('it goes on after a take, and leaves that file alone', () async {
        final first = await start();
        await harness.record(_part);
        final take = takeOf(await first.stop());
        final second = await start(onto: take);
        expect(second.state.value.elapsed, take.duration);
        await harness.record(_part);
        final output = await second.stop();
        expect(output.duration.inMilliseconds, lasts(_part * 2));
        expect(output.path, isNot(take.path));
        expect(harness.exists(take.path), isTrue);
      });

      test(
        'its sound is given as it is recorded, without the take before',
        () async {
          final first = await start();
          await harness.record(_part);
          final take = takeOf(await first.stop());
          var samples = 0;
          final second = begin(
            onto: take,
            onSound: (block) => samples += block.length,
          );
          await second.started;
          await harness.record(_part);
          final output = await second.stop();
          final heard = Duration(
            microseconds: samples * 1000000 ~/ OggOpusCodec.sampleRate,
          );
          expect(
            (take.duration + heard).inMilliseconds,
            closeTo(
              output.duration.inMilliseconds,
              harness.tolerance.inMilliseconds + 20,
            ),
          );
        },
      );

      test('it goes on after the kept part of a take', () async {
        final first = await start();
        await harness.record(_part);
        const trim = RecordTrim(
          Duration(milliseconds: 100),
          Duration(milliseconds: 200),
        );
        final second = await start(
          onto: takeOf(await first.stop(), trim: trim),
        );
        expect(second.state.value.elapsed, trim.duration);
        await harness.record(_part);
        final output = await second.stop();
        expect(output.duration.inMilliseconds, lasts(_part + trim.duration));
      });

      test(
        'it cuts a take into a file of its own, and deletes files',
        () async {
          final recording = await start();
          await harness.record(_part);
          final whole = await recording.stop();
          const trim = RecordTrim(
            Duration(milliseconds: 50),
            Duration(milliseconds: 250),
          );
          final cut = await harness.recorder.cut(
            takeOf(whole, trim: trim),
            outputPath: nextPath(),
          );
          expect(cut.duration.inMilliseconds, lasts(trim.duration));
          expect(cut.path, isNot(whole.path));
          expect(harness.exists(whole.path), isTrue);
          for (final path in [cut.path, whole.path]) {
            await harness.recorder.delete(path);
            await harness.recorder.delete(path);
            expect(harness.exists(path), isFalse);
          }
        },
      );

      for (final reason in SoundRefusal.values) {
        test(
          'refused (${reason.name}), it does not start and says so',
          () async {
            final refuse = harness.refuse;
            if (refuse == null) return markTestSkipped('Nothing refuses here.');
            refuse(reason);
            final path = nextPath();
            final recording = begin(path: path);
            final refused = throwsA(
              isA<CaptureRefused>().having((e) => e.reason, 'reason', reason),
            );
            await expectLater(recording.started, refused);
            await expectLater(recording.output, refused);
            expect(recording.state.value.phase, VoiceRecordingPhase.done);
            expect(recording.state.value.elapsed, Duration.zero);
            await recording.cancel();
            expect(harness.exists(path), isFalse);
          },
        );
      }

      test('a refused resume leaves it paused, with nothing lost', () async {
        final refuse = harness.refuse;
        if (refuse == null) return markTestSkipped('Nothing refuses here.');
        final recording = await start();
        await harness.record(_part);
        await recording.pause();
        refuse(SoundRefusal.callInProgress);
        await expectLater(recording.resume(), throwsA(isA<CaptureRefused>()));
        expect(recording.state.value.phase, VoiceRecordingPhase.paused);
        await recording.resume();
        await harness.record(_part);
        final output = await recording.stop();
        expect(output.duration.inMilliseconds, lasts(_part * 2));
      });

      test('without access it does not start', () async {
        final deny = harness.deny;
        if (deny == null) return markTestSkipped('Access is granted here.');
        deny();
        expect(await harness.recorder.requestPermission(), isFalse);
        await expectLater(
          begin().started,
          throwsA(isA<CapturePermissionDenied>()),
        );
      });

      for (final cause in [VoicePause.soundLost, VoicePause.deviceLost]) {
        test('it pauses by itself (${cause.name}) and can go on', () async {
          final FutureOr<void> Function()? lose = switch (cause) {
            VoicePause.deviceLost => harness.loseDevice,
            _ => harness.loseSound,
          };
          if (lose == null) return markTestSkipped('It cannot be lost here.');
          final recording = await start();
          await harness.record(_part);
          await lose();
          await pumpEventQueue();
          expect(recording.state.value.phase, VoiceRecordingPhase.paused);
          expect(recording.state.value.pause, cause);
          await recording.resume();
          await harness.record(_part);
          final output = await recording.stop();
          expect(output.duration.inMilliseconds, lasts(_part * 2));
        });
      }
    });
  }
}

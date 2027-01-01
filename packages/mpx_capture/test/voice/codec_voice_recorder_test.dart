import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_capture/testing.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

/// The recorder over fakes, with files in a directory of its own.
final class _Rig {
  _Rig({
    VoiceRecordPolicy policy = VoiceRecordPolicy.ios,

    PcmProcessor? Function()? createProcessor,
  }) {
    recorder = CodecVoiceRecorder(
      hand: hand,
      codec: codec,
      arbiter: arbiter,
      policy: policy,
      readInput: () => input,
      createProcessor: createProcessor,
      startTimer: timers.start,
    );
  }

  final Directory directory = Directory.systemTemp.createTempSync('mpx_voice_');
  final FakePcmCaptureHand hand = FakePcmCaptureHand();
  final FakeOggOpusCodec codec = FakeOggOpusCodec();
  final FakeSoundArbiter arbiter = FakeSoundArbiter();
  final ManualTimers timers = ManualTimers();
  SoundInput input = const SoundInput.system();
  late final CodecVoiceRecorder recorder;
  int _files = 0;

  String nextPath() => '${directory.path}/${_files++}.ogg';

  VoiceRecording begin({
    RecordedTake? onto,
    Future<void> Function()? opensAfter,
    SoundClaim claim = const SoundClaim(SoundKind.voiceRecording),
    void Function(Float32List samples)? onSound,
  }) => recorder.start(
    outputPath: nextPath(),
    onto: onto,
    opensAfter: opensAfter,
    claim: claim,
    onSound: onSound,
  );

  Future<VoiceRecording> start({RecordedTake? onto}) async {
    final recording = begin(onto: onto);
    await recording.started;
    return recording;
  }

  Future<void> speak(int milliseconds, {double loudness = 0.5}) async {
    hand.speak(Duration(milliseconds: milliseconds), loudness: loudness);
    await settle();
  }

  Future<void> settle() async {
    // Files are written by the system, off the event queue.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await pumpEventQueue();
  }

  Future<Float32List> samplesOf(VoiceOutput output) async {
    final decoder = await codec.openDecoder(
      File(output.path).readAsBytesSync(),
    );
    return decoder.read(decoder.length);
  }

  void dispose() => directory.deleteSync(recursive: true);
}

void main() {
  late _Rig rig;

  void setRig(_Rig value) {
    rig = value;
    addTearDown(value.dispose);
  }

  group('CodecVoiceRecorder', () {
    VoiceRecorderContract.run(() {
      final rig = _Rig();
      return VoiceRecorderHarness(
        recorder: rig.recorder,
        outputDirectory: rig.directory.path,
        record: (time) => rig.speak(time.inMilliseconds),
        exists: (path) => File(path).existsSync(),
        refuse: (reason) => rig.arbiter.refuseNext = reason,
        deny: () => rig.hand.permission = MicrophonePermission.denied,
        loseSound: () => rig.arbiter.last.give(const SoundVerdict.pause()),
        loseDevice: rig.hand.loseDevice,
        dispose: rig.dispose,
      );
    });
  });

  group('waveform', () {
    test('the live one is the codec\'s of the finished file', () async {
      setRig(_Rig());
      final recording = await rig.start();
      for (var i = 1; i < 8; i++) {
        await rig.speak(130, loudness: i / 10);
        if (i.isEven) {
          await recording.pause();
          await recording.resume();
        }
      }
      final live = recording.waveform;
      final output = await recording.stop();
      expect(
        live,
        await rig.codec.waveformOf(File(output.path).readAsBytesSync()),
      );
      expect(output.waveform, live);
    });

    test('recorded onto a take, it is that of the whole', () async {
      setRig(_Rig());
      final first = await rig.start();
      await rig.speak(400, loudness: 0.9);
      final take = await first.stop();
      final second = await rig.start(
        onto: RecordedTake(
          path: take.path,
          kind: RecordKind.voice,
          duration: take.duration,
          waveform: take.waveform.peaks,
          trim: const RecordTrim(
            Duration(milliseconds: 50),
            Duration(milliseconds: 250),
          ),
        ),
      );
      await rig.speak(300, loudness: 0.2);
      final live = second.waveform;
      final output = await second.stop();
      expect(output.waveform, live);
      expect(output.duration, const Duration(milliseconds: 500));
    });
  });

  group('the sound arbiter', () {
    test('refused, it opens no microphone and starts no encoder', () async {
      setRig(_Rig());
      rig.arbiter.refuseNext = SoundRefusal.callInProgress;
      final recording = rig.begin();
      await expectLater(
        recording.started,
        throwsA(
          isA<CaptureRefused>().having(
            (error) => error.reason,
            'reason',
            SoundRefusal.callInProgress,
          ),
        ),
      );
      expect(rig.hand.opened, isEmpty);
      expect(rig.codec.encoders, isEmpty);
      expect(rig.directory.listSync(), isEmpty);
      expect(rig.arbiter.holding, isEmpty);
    });

    test('without access nothing is claimed', () async {
      setRig(_Rig());
      rig.hand.permission = MicrophonePermission.undecided;
      await expectLater(
        rig.begin().started,
        throwsA(isA<CapturePermissionDenied>()),
      );
      expect(rig.arbiter.handles, isEmpty);
      expect(rig.hand.asked, 0);
    });

    test('it files the claim it is given and waits for its turn', () async {
      setRig(_Rig());
      final player = rig.arbiter.file(const SoundClaim(SoundKind.voiceMessage));
      const claim = SoundClaim(
        SoundKind.voiceRecording,
        output: SoundOutput.earpiece(),
      );
      final recording = rig.begin(claim: claim);
      await rig.settle();
      expect(rig.arbiter.last.claim, claim);
      expect(player.verdict, isA<SoundVerdict$Pause>());
      expect(rig.hand.isOpen, isFalse);
      player.answer(SoundAnswer.done);
      await recording.started;
      expect(rig.hand.isOpen, isTrue);
    });

    test('a pause frees the microphone, then gives the claim up', () async {
      setRig(_Rig());
      final recording = await rig.start();
      final handle = rig.arbiter.last;
      await recording.pause();
      expect(rig.hand.isOpen, isFalse);
      expect(handle.isOver, isTrue);
      await recording.resume();
      expect(rig.arbiter.last, isNot(handle));
      expect(rig.arbiter.last.isOver, isFalse);
    });

    for (final verdict in const [SoundVerdict.pause(), SoundVerdict.stop()]) {
      test('$verdict is answered once the microphone is free', () async {
        setRig(_Rig());
        final recording = await rig.start();
        final handle = rig.arbiter.last..give(verdict);
        expect(recording.state.value.pause, VoicePause.soundLost);
        expect(handle.answers, isEmpty);
        await rig.settle();
        expect(rig.hand.isOpen, isFalse);
        expect(handle.answers, [SoundAnswer.done]);
        expect(handle.isOver, isTrue);
      });
    }

    test('lost before it began, it does not start', () async {
      setRig(_Rig());
      final recording = rig.begin(opensAfter: () => Completer<void>().future);
      await rig.settle();
      rig.arbiter.last.give(const SoundVerdict.stop());
      await expectLater(
        recording.started,
        throwsA(
          isA<CaptureFailed>().having(
            (error) => error.code,
            'code',
            CaptureFailed.interrupted,
          ),
        ),
      );
      await recording.cancel();
      expect(rig.arbiter.holding, isEmpty);
      expect(rig.directory.listSync(), isEmpty);
    });

    test('a verdict that leaves the sound changes nothing', () async {
      setRig(_Rig());
      final recording = await rig.start();
      rig.arbiter.last.give(const SoundVerdict.goOnAtLevel(0.5));
      await rig.speak(100);
      expect(recording.state.value.phase, VoiceRecordingPhase.recording);
    });
  });

  group('failures', () {
    test('a microphone that does not open is typed, and its file is '
        'gone', () async {
      setRig(_Rig());
      rig.hand.failNext = const CaptureFailed('busy', code: 'busy');
      final recording = rig.begin();
      await expectLater(recording.started, throwsA(isA<CaptureFailed>()));
      await recording.cancel();
      expect(rig.directory.listSync(), isEmpty);
      expect(rig.arbiter.holding, isEmpty);
    });

    test('a codec that is not there is typed', () async {
      setRig(_Rig());
      rig.codec.failure = const OggOpusFailed(OggOpusFailed.codec);
      await expectLater(
        rig.begin().started,
        throwsA(
          isA<CaptureFailed>().having(
            (error) => error.code,
            'code',
            OggOpusFailed.codec,
          ),
        ),
      );
    });

    test('a pause takes a resume back', () async {
      setRig(_Rig());
      final recording = await rig.start();
      await recording.pause();
      final player = rig.arbiter.file(const SoundClaim(SoundKind.voiceMessage));
      final resumed = expectLater(
        recording.resume(),
        throwsA(isA<CaptureCancelled>()),
      );
      await rig.settle();
      await recording.pause();
      await resumed;
      expect(recording.state.value.phase, VoiceRecordingPhase.paused);
      player.answer(SoundAnswer.done);
      await rig.settle();
      expect(rig.hand.isOpen, isFalse);
    });
  });

  group('the processor slot', () {
    test('what it gives is recorded, to the last sample', () async {
      setRig(_Rig(createProcessor: () => FakePcmProcessor(gain: 0.5)));
      final recording = await rig.start();
      rig.hand
        ..give(Float32List.fromList([0.5, 1]))
        ..give(Float32List.fromList([-1, 0.25]));
      await rig.settle();
      final output = await recording.stop();
      expect(await rig.samplesOf(output), [0.25, 0.5, -0.5, 0.125]);
    });

    test('one that breaks down is dropped', () async {
      setRig(
        _Rig(
          createProcessor: () =>
              FakePcmProcessor()..failNext = StateError('broken'),
        ),
      );
      final recording = await rig.start();
      rig.hand.give(Float32List.fromList([0.5, 1]));
      await rig.settle();
      expect(await rig.samplesOf(await recording.stop()), [0.5, 1]);
    });

    test('and that is reported', () async {
      final events = RecordingDiagnostics.install();
      setRig(
        _Rig(
          createProcessor: () =>
              FakePcmProcessor()..failNext = StateError('broken'),
        ),
      );
      final recording = await rig.start();
      rig.hand.give(Float32List.fromList([0.5, 1]));
      await rig.settle();
      await recording.stop();
      expect(events.events, [
        isMpxEvent(
          level: MpxEventLevel.warning,
          op: RecordOp.processorDropped,
          error: isStateError,
        ),
      ]);
    });
  });

  group('the waveform is as the policy says', () {
    // A shout and, twice as long, a tenth of it.
    Future<VoiceOutput> speakUnder(VoiceRecordPolicy policy) async {
      setRig(_Rig(policy: policy));
      final recording = await rig.start();
      await rig.speak(100, loudness: 1);
      await rig.speak(200, loudness: 0.1);
      return recording.stop();
    }

    final short = VoiceRecordPolicy.ios.copyWith(waveformLength: 3);

    test('as long', () async {
      final output = await speakUnder(short);
      expect(output.waveform.peaks, hasLength(3));
      final AudioWaveform(:peaks) = output.waveform;
      expect(peaks.first, greaterThan(peaks.last));
    });

    test('as high', () async {
      final low = (await speakUnder(short)).waveform.peaks.last;
      final high = (await speakUnder(
        short.copyWith(waveformHeadroom: 0.5),
      )).waveform.peaks.last;
      expect(high, greaterThan(low));
    });

    test('as quiet, after a cut too', () async {
      final output = await speakUnder(
        short.copyWith(waveformFloor: 1, waveformHeadroom: 0.5),
      );
      expect(output.waveform.peaks.last, 3);
      final cut = await rig.recorder.cut(
        RecordedTake(
          path: output.path,
          kind: RecordKind.voice,
          duration: output.duration,
          waveform: output.waveform.peaks,
          trim: const RecordTrim(
            Duration(milliseconds: 150),
            Duration(milliseconds: 300),
          ),
        ),
        outputPath: rig.nextPath(),
      );
      expect(cut.waveform.peaks, [3, 3, 3]);
    });
  });

  test('one level scale: 1 is reached, silence is 0', () async {
    setRig(_Rig());
    final recording = await rig.start();
    await rig.speak(64, loudness: 0);
    expect(recording.state.value.level, 0);
    await rig.speak(64, loudness: 0.05);
    expect(recording.state.value.level, closeTo(0.05 / 1.414 / 0.11, 0.05));
    await rig.speak(64, loudness: 1);
    expect(recording.state.value.level, 1);
  });

  group('policy table', () {
    for (final platform in SoundPlatform.values) {
      final policy = VoiceRecordPolicy.of(platform);

      test('V-13 (R-03, R-04, R-05) ${platform.name}: the encoder', () async {
        setRig(_Rig(policy: policy));
        final recording = rig.begin();
        await rig.settle();
        rig.timers.elapse(const Duration(seconds: 1));
        await recording.started;
        final settings = rig.codec.encoders.single;
        expect(settings.bitrate, switch (platform) {
          SoundPlatform.android || SoundPlatform.ios => 30720,
          SoundPlatform.desktop || SoundPlatform.web => 32000,
        });
        expect(settings.tuning, OggOpusTuning.audio);
        expect(settings.pageDuration, const Duration(seconds: 1));
      });

      test('R-06 ${platform.name}: nothing works on the sound', () async {
        setRig(_Rig(policy: policy.copyWith(startDelay: Duration.zero)));
        final recording = await rig.start();
        const second = OggOpusCodec.sampleRate;
        rig.hand.give(Float32List(second * 2)..fillRange(0, second * 2, 0.5));
        await rig.settle();
        final samples = await rig.samplesOf(await recording.stop());
        expect(samples, hasLength(second * 2));
        expect(samples[second], 0.5);
      });

      test('V-14 (R-69) ${platform.name}: who listens gets it unshaped, at '
          'once', () async {
        setRig(_Rig(policy: policy.copyWith(startDelay: Duration.zero)));
        final heard = <double>[];
        final recording = rig.begin(onSound: heard.addAll);
        await rig.settle();
        await recording.started;
        const second = OggOpusCodec.sampleRate;
        rig.hand.give(Float32List(second)..fillRange(0, second, 0.5));
        await rig.settle();
        // Neither a silent beginning, nor an end that is held back.
        expect(heard, hasLength(second));
        expect(heard.every((sample) => sample == 0.5), isTrue);
        await recording.stop();
        expect(heard, hasLength(second));
      });

      test('V-13 V-14 (R-07) ${platform.name}: head and tail', () async {
        setRig(_Rig(policy: policy.copyWith(startDelay: Duration.zero)));
        final recording = await rig.start();
        const second = OggOpusCodec.sampleRate;
        rig.hand.give(Float32List(second * 2)..fillRange(0, second * 2, 0.5));
        await rig.settle();
        final samples = await rig.samplesOf(await recording.stop());
        double at(int milliseconds) => samples[second ~/ 1000 * milliseconds];
        final isShaped = platform == SoundPlatform.desktop;
        expect(at(0), isShaped ? 0 : 0.5);
        expect(at(399), isShaped ? 0 : 0.5);
        expect(at(550), isShaped ? closeTo(0.25, 0.01) : 0.5);
        expect(at(700), 0.5);
        expect(at(1699), 0.5);
        expect(at(1850), isShaped ? closeTo(0.25, 0.01) : 0.5);
        expect(samples.last, isShaped ? 0 : 0.5);
      });

      for (final played in [false, true]) {
        test('V-14 (R-08) ${platform.name}: the delay, '
            '${played ? 'something played' : 'in silence'}', () async {
          setRig(_Rig(policy: policy));
          if (played) {
            rig.arbiter
              ..pausesOthers = false
              ..file(const SoundClaim(SoundKind.voiceMessage));
          }
          final delay = switch (platform) {
            SoundPlatform.android => played ? 500 : 50,
            SoundPlatform.desktop => 120,
            SoundPlatform.ios || SoundPlatform.web => 0,
          };
          final recording = rig.begin();
          await rig.settle();
          if (delay > 0) {
            rig.timers.elapse(Duration(milliseconds: delay - 1));
            await rig.settle();
            expect(rig.hand.isOpen, isFalse);
            rig.timers.elapse(const Duration(milliseconds: 1));
          }
          await recording.started;
          expect(rig.hand.isOpen, isTrue);
        });
      }

      test('V-19 (R-09) ${platform.name}: the microphone', () async {
        final routes = SoundPolicies.of(platform).routes;
        var inputs = const SoundInputs();
        setRig(_Rig());
        Future<SoundInput> opens() async {
          rig.input = routes.inputOf(inputs);
          final recording = await rig.start();
          await recording.cancel();
          return rig.hand.opened.last;
        }

        final unset = await opens();
        inputs = const SoundInputs(inputDevice: 'headset');
        final chosen = await opens();
        inputs = const SoundInputs(
          switches: {SoundSwitch.headsetMicrophone: true},
        );
        final switched = await opens();
        expect(
          [unset, chosen, switched],
          switch (platform) {
            SoundPlatform.android => const [
              SoundInput.system(),
              SoundInput.system(),
              SoundInput.headset(),
            ],
            SoundPlatform.ios => const [
              SoundInput.headset(),
              SoundInput.headset(),
              SoundInput.headset(),
            ],
            SoundPlatform.desktop || SoundPlatform.web => const [
              SoundInput.system(),
              SoundInput.device('headset'),
              SoundInput.system(),
            ],
          },
        );
      });
    }

    test('R-10: the time is counted from the samples', () async {
      setRig(_Rig());
      final recording = await rig.start();
      rig.hand.give(Float32List(91234));
      await rig.settle();
      expect(
        (await recording.stop()).duration,
        const Duration(microseconds: 91234 * 1000000 ~/ 48000),
      );
    });

    test('S-05: the microphone opens when the start sound is over, and none '
        'of it is recorded', () async {
      setRig(_Rig());
      final over = Completer<void>();
      final recording = rig.begin(opensAfter: () => over.future);
      await rig.settle();
      expect(rig.arbiter.holding, hasLength(1));
      expect(rig.hand.isOpen, isFalse);
      over.complete();
      await recording.started;
      expect(rig.hand.isOpen, isTrue);
    });
  });
}

import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_capture/testing.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

/// A session of one platform over fakes, with the host's speech.
final class _Rig {
  _Rig(
    this.platform, {
    RecordSpeechPolicy? speech,
    bool hasEntry = true,
    bool hasDictation = true,
  }) {
    session = CaptureRecordSession(
      voice: voice,
      store: host.store,
      sender: host.sender,
      policy: RecordSessionPolicy.of(platform).copyWith(speech: speech),
      createPath: (_) => '/takes/${_files++}',
      rules: host.rules,
      speech: hasEntry ? host.speech : null,
      dictation: hasDictation
          ? DictationRecorder(
              hand: hand,
              arbiter: arbiter,
              readClaim: () => SoundPolicies.of(platform).arbitration.dictation,
              policy: VoiceRecordPolicy.of(platform),
            )
          : null,
      lifecycle: lifecycle,
    );
    session.phase.addListener(() => phases.add(phase));
    session.cues.listen(cues.add);
  }

  static const String owner = 'owner';

  final SoundPlatform platform;
  final RecordDictationHost host = RecordDictationHost();
  final FakeVoiceRecorder voice = FakeVoiceRecorder();
  final FakePcmCaptureHand hand = FakePcmCaptureHand();
  final FakeSoundArbiter arbiter = FakeSoundArbiter();
  final ManualPlaybackLifecycleSource lifecycle = ManualPlaybackLifecycleSource(
    initial: AppLifecycleState.resumed,
  );
  late final CaptureRecordSession session;
  final List<RecordPhase> phases = [];
  final List<RecordCue> cues = [];
  int _files = 0;

  RecordPhase get phase => session.phase.value;
  FakeRecordListening get listening => host.recogniser.last;

  LiveDictation get dictation => switch (phase) {
    RecordPhase$DictatingHeld(:final dictation) ||
    RecordPhase$DictatingLocked(:final dictation) ||
    RecordPhase$DictationPaused(:final dictation) => dictation,
    _ => throw StateError('$phase'),
  };

  SpokenText? get transcript => switch (phase) {
    RecordPhase$RecordingHeld(:final recording) ||
    RecordPhase$RecordingLocked(:final recording) ||
    RecordPhase$Paused(:final recording) => recording.transcript,
    RecordPhase$Preview(:final take) => take.keptTranscript,
    _ => throw StateError('$phase'),
  };

  RecordRefusal? get refusal =>
      phases.whereType<RecordPhase$Refused>().lastOrNull?.reason;

  void say(String text) => listening.say(RecordDictationContract.wordsOf(text));

  /// Dictates held, with [text] said in a second.
  Future<void> dictate({String text = 'one two'}) async {
    host.access = RecordSpeechAccess.insteadOfVoice;
    session.dictate(owner);
    await pumpEventQueue();
    hand.speak(const Duration(seconds: 1));
    await pumpEventQueue();
    say(text);
  }

  /// Records a voice, locked, with [text] said in three seconds.
  Future<void> record({String text = 'one two three'}) async {
    session
      ..start(owner)
      ..lock();
    await pumpEventQueue();
    voice.last.record(const Duration(seconds: 3));
    await pumpEventQueue();
    say(text);
  }

  Future<void> preview() async {
    await record();
    session.stopToPreview();
    await pumpEventQueue();
  }

  Future<void> dispose() async {
    await session.dispose();
    lifecycle.dispose();
  }
}

void main() {
  const second = OggOpusCodec.sampleRate;
  const android = SoundPlatform.android;

  for (final platform in SoundPlatform.values) {
    group('CaptureRecordSession, speech on, ${platform.name}', () {
      late RecordDictationHost given;
      RecordDictationContract.run(
        (host) {
          given = host;
          final voice = FakeVoiceRecorder();
          final hand = FakePcmCaptureHand();
          var files = 0;
          return RecordSessionHarness(
            session: CaptureRecordSession(
              voice: voice,
              store: host.store,
              sender: host.sender,
              policy: RecordSessionPolicy.of(
                platform,
              ).copyWith(speech: RecordDictationHost.policy),
              createPath: (_) => '/takes/${files++}',
              rules: host.rules,
              speech: host.speech,
              dictation: DictationRecorder(
                hand: hand,
                arbiter: FakeSoundArbiter(),
                readClaim: () =>
                    SoundPolicies.of(platform).arbitration.dictation,
                policy: VoiceRecordPolicy.of(platform),
              ),
            ),
            record: (time) => voice.last.record(time),
            refuseNext: () =>
                hand.failNext = voice.failNext = const CaptureFailed('refused'),
          );
        },
        hear: (_, text) => given.recogniser.last.say(text),
        holdWords: (_) => given.recogniser.endsWithSound = false,
        endWords: (_, text) => given.recogniser.last.finish(text),
      );
    });
  }

  for (final platform in SoundPlatform.values) {
    final isAndroid = platform == android;

    test('V-56 ${platform.name}: the preset', () {
      expect(
        RecordSessionPolicy.of(platform).speech,
        RecordSpeechPolicy.of(platform),
      );
    });

    test('S-90 (O-04) ${platform.name}: without the entry nothing is '
        'reachable', () async {
      final rig = _Rig(platform, hasEntry: false);
      addTearDown(rig.dispose);
      expect(rig.session.dictationFor(_Rig.owner), RecordDictationOffer.none);
      expect(rig.session.dictate(_Rig.owner), isFalse);
      rig.session
        ..start(_Rig.owner)
        ..lock();
      await pumpEventQueue();
      rig.voice.last.record(const Duration(seconds: 3));
      expect(rig.session.dictate(_Rig.owner), isFalse);
      expect(rig.transcript, isNull);
      rig.session.stopToPreview();
      await pumpEventQueue();
      rig.session
        ..sendText()
        ..keepText();
      expect(rig.phase, isA<RecordPhase$Preview>());
      expect(rig.hand.opened, isEmpty);
    });

    test('V-56 ${platform.name}: with the entry, by the preset', () async {
      final rig = _Rig(platform);
      addTearDown(rig.dispose);
      rig.host.access = RecordSpeechAccess.insteadOfVoice;
      expect(rig.session.dictate(_Rig.owner), isTrue);
      rig.session.cancel();
      rig.host.access = RecordSpeechAccess.besideVoice;
      rig.session
        ..start(_Rig.owner)
        ..lock();
      await pumpEventQueue();
      expect(rig.transcript, const SpokenText());
    });

    test('S-118 (A-29) ${platform.name}: the claim', () async {
      final rig = _Rig(platform, speech: RecordSpeechPolicy.android);
      addTearDown(rig.dispose);
      await rig.dictate();
      expect([
        for (final handle in rig.arbiter.handles) handle.claim.kind,
      ], isAndroid ? isEmpty : [SoundKind.voiceRecording]);
      rig.session.keepText();
      await pumpEventQueue();
      expect(rig.arbiter.holding, isEmpty);
    });

    test('S-114 (R-68) ${platform.name}: in the background', () async {
      final rig = _Rig(platform, speech: RecordSpeechPolicy.android);
      addTearDown(rig.dispose);
      await rig.dictate();
      rig.lifecycle.emit(AppLifecycleState.paused);
      await pumpEventQueue();
      final isPhone = isAndroid || platform == SoundPlatform.ios;
      expect(
        rig.phase,
        isPhone ? isA<RecordPhase$Idle>() : isA<RecordPhase$DictatingHeld>(),
      );
      expect(rig.host.sink.kept, hasLength(isPhone ? 1 : 0));
    });
  }

  group('table', () {
    late _Rig rig;
    void row(String id, String what, Future<void> Function() body) =>
        test('$id: $what', () async {
          rig = _Rig(android, speech: RecordDictationHost.policy);
          addTearDown(rig.dispose);
          await body();
        });

    row('S-100 (R-68)', 'no voice, no file, the sound to the host', () async {
      await rig.dictate();
      expect(rig.phases.first, isA<RecordPhase$Starting>());
      expect(rig.phase, isA<RecordPhase$DictatingHeld>());
      expect(rig.voice.recordings, isEmpty);
      expect(rig.listening.ownerKey, _Rig.owner);
      expect(rig.listening.samples, second);
      expect(rig.dictation.elapsed, const Duration(seconds: 1));
      expect(rig.dictation.level, greaterThan(0));
    });

    row('S-101 (R-68)', 'locked while it starts', () async {
      rig.host.access = RecordSpeechAccess.insteadOfVoice;
      rig.session
        ..dictate(_Rig.owner)
        ..lock();
      await pumpEventQueue();
      expect(rig.phase, isA<RecordPhase$DictatingLocked>());
    });

    row('S-102 (R-68, R-21)', 'ended while it starts', () async {
      rig.host.access = RecordSpeechAccess.insteadOfVoice;
      rig.session
        ..dictate(_Rig.owner)
        ..keepText();
      expect(rig.phase, isA<RecordPhase$Idle>());
      await pumpEventQueue();
      expect(rig.hand.isOpen, isFalse);
      expect(rig.listening.isLetGo, isTrue);
    });

    row('S-103 (R-67)', 'a held voice gives its microphone over', () async {
      rig.host.wantsTranscript = false;
      rig.session.start(_Rig.owner);
      await pumpEventQueue();
      rig.voice.last.record(const Duration(seconds: 3));
      expect(rig.session.dictate(_Rig.owner), isTrue);
      expect(rig.phase, isA<RecordPhase$DictatingLocked>());
      expect(rig.hand.isOpen, isFalse, reason: 'the voice has it still');
      await pumpEventQueue();
      expect(rig.hand.isOpen, isTrue);
      expect(rig.voice.last.state.value.phase, VoiceRecordingPhase.done);
      expect(rig.voice.files, isEmpty);
      expect(rig.cues, [RecordCue.started, RecordCue.started]);
    });

    row('S-104 (R-67)', 'a starting voice too', () async {
      rig.host.wantsTranscript = false;
      rig.voice.startsByItself = false;
      rig.session.start(_Rig.owner);
      await pumpEventQueue();
      expect(rig.session.dictate(_Rig.owner), isTrue);
      await pumpEventQueue();
      expect(rig.hand.isOpen, isTrue);
      expect(rig.phase, isA<RecordPhase$DictatingLocked>());
    });

    row('S-105 (R-67)', 'another owner does not turn it', () async {
      rig.host.wantsTranscript = false;
      rig.session.start(_Rig.owner);
      await pumpEventQueue();
      expect(rig.session.dictate('other'), isFalse);
      expect(rig.phase, isA<RecordPhase$RecordingHeld>());
    });

    row('S-107 (R-68)', 'waits for the last words', () async {
      rig.host.recogniser.endsWithSound = false;
      await rig.dictate();
      rig.session.keepText();
      await pumpEventQueue();
      expect(rig.phase, isA<RecordPhase$Finishing>());
      expect(rig.hand.isOpen, isFalse);
      expect(rig.listening.isSoundOver, isTrue);
      rig.listening.finish(RecordDictationContract.wordsOf('one two three'));
      await pumpEventQueue();
      expect(rig.host.sink.kept, [(_Rig.owner, 'one two three')]);
      expect(rig.phase, isA<RecordPhase$Idle>());
    });

    row('S-109 (R-68)', 'cancelled, all is let go', () async {
      await rig.dictate();
      rig.session.cancel();
      await pumpEventQueue();
      expect(rig.listening.isLetGo, isTrue);
      expect(rig.hand.isOpen, isFalse);
      expect(rig.host.sink.kept, isEmpty);
    });

    row('S-110 (R-68)', 'a pause closes the microphone', () async {
      await rig.dictate();
      rig.session.pause();
      await pumpEventQueue();
      expect(rig.phase, isA<RecordPhase$DictationPaused>());
      expect(rig.hand.isOpen, isFalse);
      expect(rig.listening.isSoundOver, isFalse);
      rig.session.resume();
      await pumpEventQueue();
      expect(rig.hand.isOpen, isTrue);
      expect(rig.phase, isA<RecordPhase$DictatingLocked>());
      expect(rig.host.recogniser.listenings, hasLength(1));
      rig.hand.speak(const Duration(seconds: 1));
      await pumpEventQueue();
      expect(rig.listening.samples, 2 * second);
      expect(rig.dictation.elapsed, const Duration(seconds: 2));
    });

    row('S-110 (R-68)', 'a pause while it goes on holds', () async {
      await rig.dictate();
      rig.session
        ..pause()
        ..resume()
        ..pause();
      await pumpEventQueue();
      expect(rig.phase, isA<RecordPhase$DictationPaused>());
      expect(rig.hand.isOpen, isFalse);
      rig.session.resume();
      await pumpEventQueue();
      expect(rig.hand.isOpen, isTrue);
    });

    row('S-110 (R-26)', 'going on refused loses nothing', () async {
      await rig.dictate();
      rig.session.pause();
      await pumpEventQueue();
      rig.hand.failNext = const CaptureFailed('busy');
      rig.session.resume();
      await pumpEventQueue();
      expect(rig.refusal, const RecordRefusal.failed());
      expect(rig.phase, isA<RecordPhase$DictationPaused>());
      expect(rig.dictation.text.text, 'one two');
      rig.session.resume();
      await pumpEventQueue();
      expect(rig.phase, isA<RecordPhase$DictatingLocked>());
      rig.session.keepText();
      await pumpEventQueue();
      expect(rig.host.sink.kept, hasLength(1));
    });

    row('S-111 (R-68)', 'the microphone is gone', () async {
      await rig.dictate();
      rig.hand.loseDevice();
      await pumpEventQueue();
      expect(rig.phase, isA<RecordPhase$DictationPaused>());
      expect(rig.dictation.text.text, 'one two');
      expect(rig.cues.last, RecordCue.paused);
      rig.session.resume();
      await pumpEventQueue();
      expect(rig.phase, isA<RecordPhase$DictatingLocked>());
    });

    test('S-111 (R-68): the sound is taken', () async {
      final rig = _Rig(SoundPlatform.ios, speech: RecordSpeechPolicy.android);
      addTearDown(rig.dispose);
      await rig.dictate();
      final handle = rig.arbiter.last..give(const SoundVerdict.stop());
      await pumpEventQueue();
      expect(rig.phase, isA<RecordPhase$DictationPaused>());
      expect(handle.answers, [SoundAnswer.done]);
      expect(rig.hand.isOpen, isFalse);
    });

    test('S-118 (A-29): a refused claim opens no microphone', () async {
      final rig = _Rig(SoundPlatform.ios, speech: RecordSpeechPolicy.android);
      addTearDown(rig.dispose);
      rig.arbiter.refuseNext = SoundRefusal.callInProgress;
      rig.host.access = RecordSpeechAccess.insteadOfVoice;
      rig.session.dictate(_Rig.owner);
      await pumpEventQueue();
      expect(
        rig.refusal,
        const RecordRefusal.sound(SoundRefusal.callInProgress),
      );
      expect(rig.phase, isA<RecordPhase$Idle>());
      expect(rig.hand.opened, isEmpty);
    });

    row('S-112 (R-68)', 'a broken recogniser keeps the text', () async {
      await rig.dictate();
      rig.listening.fail();
      await pumpEventQueue();
      expect(rig.refusal, const RecordRefusal.speech(SpeechFailure.failed()));
      expect(rig.phase, isA<RecordPhase$Idle>());
      expect(rig.host.sink.kept, [(_Rig.owner, 'one two')]);
      expect(rig.hand.isOpen, isFalse);
    });

    row('S-113 (R-68)', 'the owner leaves, and another records', () async {
      await rig.dictate();
      expect(rig.session.leave(_Rig.owner), RecordLeave.mayLeave);
      expect(rig.phase, isA<RecordPhase$Idle>());
      rig.host.access = RecordSpeechAccess.besideVoice;
      rig.session.start('other');
      await pumpEventQueue();
      expect(rig.phase, isA<RecordPhase$RecordingHeld>());
      expect(rig.host.sink.kept, [(_Rig.owner, 'one two')]);
    });

    row('S-116 (R-68)', 'one not taken goes on after its text', () async {
      rig.host.sink.takesEverything = false;
      await rig.dictate();
      rig.session.sendText();
      await pumpEventQueue();
      expect(rig.phase, isA<RecordPhase$DictationPaused>());
      rig.host.sink.takesEverything = true;
      rig.session.resume();
      await pumpEventQueue();
      rig
        ..say('three')
        ..session.sendText();
      await pumpEventQueue();
      expect(rig.host.sink.sent, [(_Rig.owner, 'one two three')]);
    });

    row('S-116 (R-68)', 'one the host fails to take is reported', () async {
      final events = RecordingDiagnostics.install();
      rig.host.sink.sendError = StateError('no field');
      await rig.dictate();
      rig.session.sendText();
      await pumpEventQueue();
      expect(rig.phase, isA<RecordPhase$DictationPaused>());
      expect(events.events, [
        isMpxEvent(
          level: MpxEventLevel.warning,
          op: RecordOp.notSent,
          fields: {'text': true},
          error: isStateError,
        ),
      ]);
    });

    row('S-119 (R-68)', 'a model that comes late hears it all', () async {
      rig.host.recogniser.beginsWith = const LiveSpeechStage.loading();
      await rig.dictate(text: 'one');
      rig.session.sendText();
      await pumpEventQueue();
      final RecordPhase$Finishing(:speech) = rig.phase as RecordPhase$Finishing;
      expect(speech!.stage, const LiveSpeechStage.loading());
      expect(rig.listening.isLetGo, isFalse);
      const downloading = LiveSpeechStage.downloading(
        SpeechDownload(received: 1, total: 2),
      );
      rig.listening.go(downloading);
      expect((rig.phase as RecordPhase$Finishing).speech!.stage, downloading);
      rig
        ..say('one two')
        ..listening.go(const LiveSpeechStage.listening());
      await pumpEventQueue();
      expect(rig.host.sink.sent, [(_Rig.owner, 'one two')]);
    });

    test('S-119 (R-68): the wait has no end while a model loads', () {
      fakeAsync((async) {
        final rig = _Rig(android);
        rig.host.recogniser
          ..endsWithSound = false
          ..beginsWith = const LiveSpeechStage.loading();
        unawaited(rig.dictate());
        async.flushMicrotasks();
        async.elapse(Duration.zero);
        rig.say('one two');
        rig.session.keepText();
        async.elapse(const Duration(hours: 1));
        expect(rig.phase, isA<RecordPhase$Finishing>());
        rig.listening.go(const LiveSpeechStage.listening());
        async.elapse(const Duration(seconds: 9));
        rig.say('one two three');
        async.elapse(const Duration(seconds: 9));
        expect(rig.phase, isA<RecordPhase$Finishing>());
        // It says nothing and has nothing to wait for: it hangs.
        async.elapse(const Duration(seconds: 1));
        expect(rig.refusal, const RecordRefusal.speech(SpeechFailure.failed()));
        expect(rig.phase, isA<RecordPhase$Idle>());
        expect(rig.host.sink.kept, [(_Rig.owner, 'one two three')]);
        expect(rig.listening.isLetGo, isTrue);
        unawaited(rig.dispose());
        async.flushMicrotasks();
      });
    });

    row('S-119 (R-68)', 'a text without its end is not sent', () async {
      rig.host.recogniser.endsWithSound = false;
      await rig.preview();
      rig.session.sendText();
      await pumpEventQueue();
      rig.listening.fail(const SpeechFailure.noModel(fetchFailed: true));
      await pumpEventQueue();
      expect(
        rig.refusal,
        const RecordRefusal.speech(SpeechFailure.noModel(fetchFailed: true)),
      );
      expect(rig.host.sink.sent, isEmpty);
      final preview = rig.phase as RecordPhase$Preview;
      expect(preview.awaitsWords, isFalse);
      // Seen as it is, it goes.
      rig.session.sendText();
      await pumpEventQueue();
      expect(rig.host.sink.sent, [(_Rig.owner, 'one two three')]);
    });

    row('S-119 (R-69)', 'a take left with words to come gets them', () async {
      rig.host.recogniser.endsWithSound = false;
      await rig.record();
      rig.session.leave(_Rig.owner, mayAsk: false);
      await pumpEventQueue();
      expect(rig.phase, isA<RecordPhase$Idle>());
      rig.listening.finish(
        RecordDictationContract.wordsOf('one two three four'),
      );
      await pumpEventQueue();
      expect(
        rig.host.store.takes[_Rig.owner]!.transcript!.text,
        'one two three four',
      );
    });

    row('S-119 (R-69)', 'and its owner, back before, sees them come', () async {
      rig.host.recogniser.endsWithSound = false;
      await rig.preview();
      rig.session.leave(_Rig.owner, mayAsk: false);
      await rig.session.restore(_Rig.owner);
      expect((rig.phase as RecordPhase$Preview).awaitsWords, isTrue);
      rig.listening.finish(RecordDictationContract.wordsOf('one two'));
      expect(rig.transcript!.text, 'one two');
      await pumpEventQueue();
      expect(rig.host.store.takes[_Rig.owner]!.transcript!.text, 'one two');
    });

    row('S-119 (R-70)', 'back in a wait, its owner finds it again', () async {
      rig.host.recogniser.endsWithSound = false;
      await rig.preview();
      rig.session.sendText();
      await pumpEventQueue();
      rig.session.leave(_Rig.owner);
      await pumpEventQueue();
      expect(rig.host.store.takes, contains(_Rig.owner));
      await rig.session.restore(_Rig.owner);
      expect(rig.phase, isA<RecordPhase$Finishing>());
      rig.listening.finish();
      await pumpEventQueue();
      expect(rig.host.sink.sent, [(_Rig.owner, 'one two three')]);
      expect(rig.phase, isA<RecordPhase$Idle>());
      expect(rig.host.store.takes, isEmpty);
      expect(rig.voice.files, isEmpty);
    });

    row(
      'S-119 (R-70)',
      'sent while its owner is away, the take goes',
      () async {
        rig.host.recogniser.endsWithSound = false;
        await rig.preview();
        rig.session.sendText();
        await pumpEventQueue();
        rig.session.leave(_Rig.owner);
        rig.listening.finish();
        await pumpEventQueue();
        expect(rig.host.sink.sent, hasLength(1));
        expect(rig.host.store.takes, isEmpty);
        expect(rig.voice.files, isEmpty);
      },
    );

    row('S-120, S-121 (R-69)', 'heard from the start, once locked', () async {
      rig.session.start(_Rig.owner);
      await pumpEventQueue();
      rig.voice.last.record(const Duration(seconds: 1));
      await pumpEventQueue();
      expect(rig.listening.hasBegun, isFalse);
      expect(rig.listening.samples, second);
      expect(rig.transcript, isNull);
      rig.session.lock();
      await pumpEventQueue();
      expect(rig.listening.hasBegun, isTrue);
      rig.voice.last.record(const Duration(seconds: 1));
      await pumpEventQueue();
      expect(rig.listening.samples, 2 * second);
      rig.say('one');
      expect(rig.transcript!.text, 'one');
    });

    row('S-120 (R-69)', 'one never locked is never asked', () async {
      rig.session.start(_Rig.owner);
      await pumpEventQueue();
      rig.voice.last.record(const Duration(seconds: 1));
      rig.session.stopToPreview();
      await pumpEventQueue();
      expect(rig.listening.hasBegun, isFalse);
      expect(rig.listening.isLetGo, isTrue);
      expect(rig.transcript, isNull);
    });

    row('S-120 (R-69)', 'paused held, it is written from the resume', () async {
      rig.session.start(_Rig.owner);
      await pumpEventQueue();
      rig.voice.last.record(const Duration(seconds: 1));
      rig.session.pause();
      await pumpEventQueue();
      expect(rig.listening.pauses, 1);
      expect(rig.transcript, isNull);
      rig.session.resume();
      await pumpEventQueue();
      expect(rig.listening.hasBegun, isTrue);
      expect(rig.transcript, const SpokenText());
    });

    for (final (name, policy, locks) in [
      (
        'before the lock',
        RecordSpeechPolicy.android.copyWith(
          keptBeforeLock: const Duration(seconds: 2),
        ),
        false,
      ),
      (
        'after it',
        RecordSpeechPolicy.android.copyWith(
          longestWritten: () => const Duration(seconds: 2),
        ),
        true,
      ),
    ]) {
      test('S-121 (R-69): only so much sound is given, $name', () async {
        final rig = _Rig(android, speech: policy);
        addTearDown(rig.dispose);
        rig.session.start(_Rig.owner);
        if (locks) rig.session.lock();
        await pumpEventQueue();
        for (var i = 0; i < 4; i++) {
          rig.voice.last.record(const Duration(seconds: 1));
        }
        await pumpEventQueue();
        expect(rig.listening.samples, 2 * second);
        rig.session.lock();
        await pumpEventQueue();
        expect(rig.listening.isSoundOver, isTrue);
        expect(rig.phase, isA<RecordPhase$RecordingLocked>());
      });
    }

    row('S-129', 'the languages of the owner, the heard one first', () async {
      const en = SpokenLanguage('en');
      const de = SpokenLanguage('de');
      rig.host.languages = [en, de];
      await rig.record();
      expect(rig.listening.languages, [en, de]);
      rig.session.pickLanguage(de);
      rig
        ..say('eins')
        ..session.stopToPreview();
      await pumpEventQueue();
      rig.session.resume();
      await pumpEventQueue();
      expect(rig.listening.languages, [de, en]);
      expect(rig.listening.speech.value.language, de);
      expect(rig.listening.speech.value.isLanguagePicked, isTrue);
    });

    row('S-122 (R-69)', 'no second microphone', () async {
      await rig.record();
      expect(rig.hand.opened, isEmpty);
      expect(rig.arbiter.handles, isEmpty);
      expect(rig.voice.recordings, hasLength(1));
    });

    row('S-123 (R-69)', 'last words come in the preview', () async {
      rig.host.recogniser.endsWithSound = false;
      await rig.preview();
      expect(rig.transcript!.text, 'one two three');
      rig.listening.finish(
        RecordDictationContract.wordsOf('one two three four'),
      );
      expect(rig.transcript!.text, 'one two three four');
      await pumpEventQueue();
      expect(
        rig.host.store.takes[_Rig.owner]!.transcript!.text,
        'one two three four',
      );
    });

    row('S-125 (R-69)', 'words of before may still come', () async {
      rig.host.recogniser.endsWithSound = false;
      await rig.preview();
      final before = rig.listening;
      rig.session
        ..trim(const RecordTrim(Duration(seconds: 1), Duration(seconds: 3)))
        ..resume();
      await pumpEventQueue();
      rig.say('four');
      expect(rig.transcript!.text, 'two three four');
      before.finish(RecordDictationContract.wordsOf('one too free'));
      expect(rig.transcript!.text, 'too free four');
    });

    row('S-125 (R-26)', 'going on refused keeps the text', () async {
      await rig.preview();
      rig.voice.failNext = const CaptureFailed('busy');
      rig.session.resume();
      await pumpEventQueue();
      expect(rig.phase, isA<RecordPhase$Preview>());
      expect(rig.transcript!.text, 'one two three');
    });

    row('S-125 (R-21)', 'a stop while it goes on keeps the text', () async {
      await rig.preview();
      rig.voice.startsByItself = false;
      rig.session.resume();
      await pumpEventQueue();
      rig.session.stopToPreview();
      await pumpEventQueue();
      expect(rig.phase, isA<RecordPhase$Preview>());
      expect(rig.transcript!.text, 'one two three');
    });

    row('S-126 (R-69)', 'a draft comes back with its text', () async {
      await rig.record();
      rig.session.leave(_Rig.owner, mayAsk: false);
      await rig.session.restore(_Rig.owner);
      expect(rig.transcript!.text, 'one two three');
      rig.session.resume();
      await pumpEventQueue();
      rig.say('four');
      expect(rig.transcript!.text, 'one two three four');
    });

    row('S-127 (R-69)', 'a send and a cancel let it go', () async {
      rig.host.recogniser.endsWithSound = false;
      await rig.record();
      rig.session.send();
      await pumpEventQueue();
      expect(rig.listening.isLetGo, isTrue);
      expect(rig.host.sender.sent.single.$2.transcript, isNull);
      await rig.record();
      rig.session.cancel();
      expect(rig.listening.isLetGo, isTrue);
    });

    row('S-127 (R-69)', 'in the background its last words come', () async {
      rig.host.recogniser.endsWithSound = false;
      await rig.record();
      rig.lifecycle.emit(AppLifecycleState.paused);
      await pumpEventQueue();
      expect(rig.listening.isLetGo, isFalse);
      rig.listening.finish(RecordDictationContract.wordsOf('one two'));
      expect(rig.phase, isA<RecordPhase$Preview>());
      expect(rig.transcript!.text, 'one two');
    });

    row('S-128 (R-69)', 'a broken recogniser leaves the voice', () async {
      await rig.record();
      rig.listening.fail();
      rig.voice.last.record(const Duration(seconds: 1));
      expect(rig.phase, isA<RecordPhase$RecordingLocked>());
      expect(rig.transcript!.text, 'one two three');
      expect(
        (rig.phase as RecordPhase$RecordingLocked).recording.speech!.stage,
        const LiveSpeechStage.failed(SpeechFailure.failed()),
      );
      expect(rig.refusal, isNull);
    });

    row('S-130 (R-70)', 'the text goes, the take is deleted', () async {
      await rig.preview();
      rig.session.sendText();
      await pumpEventQueue();
      expect(rig.host.sink.sent, [(_Rig.owner, 'one two three')]);
      expect(rig.voice.files, isEmpty);
      expect(rig.host.store.takes, isEmpty);
      expect(rig.cues.last, RecordCue.sent);
    });

    row('S-132 (R-70)', 'an empty text sends nothing', () async {
      rig.session
        ..start(_Rig.owner)
        ..lock();
      await pumpEventQueue();
      rig.voice.last.record(const Duration(seconds: 3));
      rig.session.stopToPreview();
      await pumpEventQueue();
      final before = rig.phase;
      rig.session.sendText();
      expect(rig.phase, before);
    });

    group('by platform', () {
      _Rig rigOf(SoundPlatform platform) {
        final rig = _Rig(platform);
        addTearDown(rig.dispose);
        return rig;
      }

      for (final platform in SoundPlatform.values) {
        test('V-56 ${platform.name}: how a dictation starts', () async {
          final rig = rigOf(platform);
          await rig.dictate();
          final isLocked = platform == SoundPlatform.ios;
          expect((rig.phases.first as RecordPhase$Starting).isLocked, isLocked);
          expect(
            rig.phase,
            isLocked
                ? isA<RecordPhase$DictatingLocked>()
                : isA<RecordPhase$DictatingHeld>(),
          );
        });

        test('V-56 ${platform.name}: where its text goes', () async {
          final keeps = platform != SoundPlatform.desktop;
          final rig = rigOf(platform);
          await rig.dictate();
          rig.session.keepText();
          await pumpEventQueue();
          expect(rig.phase, isA<RecordPhase$Idle>());
          await rig.dictate();
          rig.session.leave(_Rig.owner);
          await pumpEventQueue();
          expect(rig.host.sink.kept, hasLength(keeps ? 2 : 0));
          await rig.dictate();
          rig.session.sendText();
          await pumpEventQueue();
          expect(rig.host.sink.sent, [(_Rig.owner, 'one two')]);
        });
      }

      test('V-56 desktop: one that fails stands still with its text', () async {
        final rig = rigOf(SoundPlatform.desktop);
        await rig.dictate();
        rig.listening.fail();
        await pumpEventQueue();
        expect(rig.refusal, const RecordRefusal.speech(SpeechFailure.failed()));
        expect(rig.phase, isA<RecordPhase$DictationPaused>());
        expect(rig.hand.isOpen, isFalse);
        rig.session.resume();
        await pumpEventQueue();
        rig.hand.speak(const Duration(seconds: 1));
        await pumpEventQueue();
        rig
          ..say('three')
          ..session.sendText();
        await pumpEventQueue();
        expect(rig.host.sink.sent, [(_Rig.owner, 'one two three')]);
      });

      test('V-56 web: silence ends a dictation, a model does not', () {
        fakeAsync((async) {
          final rig = _Rig(SoundPlatform.web);
          rig.host.recogniser.beginsWith = const LiveSpeechStage.loading();
          unawaited(rig.dictate(text: 'one'));
          async.elapse(const Duration(minutes: 2));
          expect(rig.phase, isA<RecordPhase$DictatingHeld>());
          rig.listening.go(const LiveSpeechStage.listening());
          async.elapse(const Duration(seconds: 20));
          rig.say('one two');
          async.elapse(const Duration(seconds: 29));
          // More sound is no word.
          rig.hand.speak(const Duration(seconds: 1));
          expect(rig.phase, isA<RecordPhase$DictatingHeld>());
          async.elapse(const Duration(seconds: 1));
          expect(rig.phase, isA<RecordPhase$Idle>());
          expect(rig.host.sink.kept, [(_Rig.owner, 'one two')]);
          unawaited(rig.dispose());
          async.flushMicrotasks();
        });
      });
    });

    row('S-04 (R-24)', 'access asked and given', () async {
      rig.voice.permission = MicrophonePermission.undecided;
      rig.host.access = RecordSpeechAccess.insteadOfVoice;
      rig.session.dictate(_Rig.owner);
      await pumpEventQueue();
      expect(rig.voice.asked, 1);
      expect(rig.phase, isA<RecordPhase$Idle>());
      rig.session.dictate(_Rig.owner);
      await pumpEventQueue();
      expect(rig.phase, isA<RecordPhase$DictatingHeld>());
    });

    row('S-03 (R-24)', 'access denied', () async {
      rig.voice.permission = MicrophonePermission.denied;
      rig.host.access = RecordSpeechAccess.insteadOfVoice;
      rig.session.dictate(_Rig.owner);
      await pumpEventQueue();
      expect(rig.refusal, const RecordRefusal.permission());
      expect(rig.phase, isA<RecordPhase$Idle>());
    });

    test('S-133 (R-69): a round is not written down', () async {
      final rig = _Rig(android);
      addTearDown(rig.dispose);
      rig.session.switchKind(_Rig.owner, RecordKind.round);
      expect(rig.session.dictate(_Rig.owner), isFalse);
      expect(rig.host.recogniser.listenings, isEmpty);
    });

    test('without a recorder for it nothing is dictated', () async {
      final rig = _Rig(android, hasDictation: false);
      addTearDown(rig.dispose);
      rig.host.access = RecordSpeechAccess.insteadOfVoice;
      expect(rig.session.dictationFor(_Rig.owner), RecordDictationOffer.none);
      expect(rig.session.dictate(_Rig.owner), isFalse);
    });

    test('disposed, it lets everything go', () async {
      final rig = _Rig(android);
      await rig.dictate();
      await rig.dispose();
      expect(rig.hand.isOpen, isFalse);
      expect(rig.listening.isLetGo, isTrue);
      expect(rig.host.sink.kept, isEmpty);
    });
  });
}

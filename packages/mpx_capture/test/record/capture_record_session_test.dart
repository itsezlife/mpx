import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_capture/testing.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

/// A session of one platform over fakes.
final class _Rig {
  _Rig(this.platform, {RecordSessionPolicy? policy}) {
    session = CaptureRecordSession(
      voice: voice,
      store: host.store,
      sender: host.sender,
      policy: policy ?? RecordSessionPolicy.of(platform),
      createPath: (_) => '/takes/${_files++}',
      rules: host.rules,
      lifecycle: lifecycle,
      startSound: () {
        startSounds++;
        return startSound;
      },
    );
    session.phase.addListener(() => phases.add(session.phase.value));
    session.cues.listen(cues.add);
  }

  static const String owner = 'owner';

  final SoundPlatform platform;
  final RecordSessionHost host = RecordSessionHost();
  final FakeVoiceRecorder voice = FakeVoiceRecorder();
  final ManualPlaybackLifecycleSource lifecycle = ManualPlaybackLifecycleSource(
    initial: AppLifecycleState.resumed,
  );
  late final CaptureRecordSession session;
  final List<RecordPhase> phases = [];
  final List<RecordCue> cues = [];
  Future<void> startSound = Future.value();
  int startSounds = 0;
  int _files = 0;

  RecordPhase get phase => session.phase.value;
  bool get isPhone =>
      platform == SoundPlatform.android || platform == SoundPlatform.ios;
  Duration get shortest => RecordSessionPolicy.of(platform).shortest;

  void record(int milliseconds) =>
      voice.last.record(Duration(milliseconds: milliseconds));

  Future<void> reach(String state, {int milliseconds = 3000}) async {
    session.start(owner);
    if (state == 'starting') return;
    await pumpEventQueue();
    record(milliseconds);
    if (state == 'held') return;
    session.lock();
    if (state == 'locked') return;
    if (state == 'paused') session.pause();
    if (state == 'preview') session.stopToPreview();
    if (state == 'finishing') {
      host.sender.gate = gate.future;
      session.send();
    }
    await pumpEventQueue();
  }

  final Completer<void> gate = Completer<void>();

  /// A word for the phase, as the table has it.
  String get state => switch (phase) {
    RecordPhase$Idle() => 'idle',
    RecordPhase$Starting() => 'starting',
    RecordPhase$RecordingHeld() => 'held',
    RecordPhase$RecordingLocked() => 'locked',
    RecordPhase$Paused() => 'paused',
    RecordPhase$Preview() => 'preview',
    RecordPhase$DictatingHeld() => 'dictating',
    RecordPhase$DictatingLocked() => 'dictating locked',
    RecordPhase$DictationPaused() => 'dictation paused',
    RecordPhase$Finishing() => 'finishing',
    RecordPhase$Refused() => 'refused',
  };

  bool get isKept => host.store.takes.containsKey(owner);

  RecordRefusal? get refusal =>
      phases.whereType<RecordPhase$Refused>().lastOrNull?.reason;

  Future<void> dispose() async {
    await session.dispose();
    lifecycle.dispose();
  }
}

void main() {
  for (final platform in SoundPlatform.values) {
    group('CaptureRecordSession, ${platform.name}', () {
      RecordSessionContract.run((host) {
        final voice = FakeVoiceRecorder();
        late Completer<void> answered;
        final engine = FakeRecordPreviewEngine();
        final arbiter = FakeSoundArbiter();
        var files = 0;
        return RecordSessionHarness(
          listen: engine.pass,
          refuseNextPlay: () =>
              arbiter.refuseNext = SoundRefusal.callInProgress,
          session: CaptureRecordSession(
            voice: voice,
            store: host.store,
            sender: host.sender,
            policy: RecordSessionPolicy.of(platform),
            createPath: (_) => '/takes/${files++}',
            rules: host.rules,
            preview: RecordPreviewPlayer(engine: engine, arbiter: arbiter),
          ),
          record: (time) => voice.last.record(time),
          refuseNext: () => voice.failNext = const CaptureFailed('refused'),
          askNext: () => voice
            ..permission = MicrophonePermission.undecided
            ..answersAfter = (answered = Completer<void>()).future,
          answer: ({required allowed}) {
            voice.answer = allowed
                ? MicrophonePermission.granted
                : MicrophonePermission.denied;
            answered.complete();
          },
          shortest: RecordSessionPolicy.of(platform).shortest,
        );
      });
    });
  }

  for (final platform in SoundPlatform.values) {
    late _Rig rig;

    /// The cell of [platform] in a row.
    T cell<T>(T android, T ios, T desktop, T web) => switch (platform) {
      SoundPlatform.android => android,
      SoundPlatform.ios => ios,
      SoundPlatform.desktop => desktop,
      SoundPlatform.web => web,
    };

    void row(String id, String what, Future<void> Function() body) {
      test('$id ${platform.name}: $what', () async {
        rig = _Rig(platform);
        addTearDown(rig.dispose);
        await body();
      });
    }

    group('table', () {
      row(
        'S-01 (V-14, R-08)',
        'starting until the microphone is open',
        () async {
          rig.voice.startsByItself = false;
          await rig.reach('starting');
          await pumpEventQueue();
          expect(rig.state, 'starting');
          expect(rig.cues, isEmpty);
          rig.voice.last.open();
          await pumpEventQueue();
          expect(rig.state, 'held');
          expect(rig.cues, [RecordCue.started]);
        },
      );

      row('S-02 (V-18, R-22, R-23)', 'the host says no', () async {
        rig.host.allowsStart = false;
        await rig.reach('starting');
        await pumpEventQueue();
        expect(rig.refusal, const RecordRefusal.notAllowed());
        expect(rig.state, 'idle');
        expect(rig.voice.recordings, isEmpty);
      });

      row('S-03 (V-18, R-24)', 'access denied', () async {
        rig.voice.permission = MicrophonePermission.denied;
        await rig.reach('starting');
        await pumpEventQueue();
        expect(rig.refusal, const RecordRefusal.permission());
        expect(rig.state, 'idle');
        expect(rig.voice.asked, 0);
      });

      row('S-04 (V-18, R-24)', 'access asked and given', () async {
        rig.voice.permission = MicrophonePermission.undecided;
        await rig.reach('starting');
        await pumpEventQueue();
        expect(rig.voice.asked, 1);
        expect(rig.state, cell('idle', 'held', 'held', 'held'));
        expect(rig.refusal, isNull);
        if (platform != SoundPlatform.android) return;
        await rig.reach('held');
        expect(rig.state, 'held');
      });

      row('S-05 (V-18, R-24)', 'access asked and denied', () async {
        rig.voice
          ..permission = MicrophonePermission.undecided
          ..answer = MicrophonePermission.denied;
        await rig.reach('starting');
        await pumpEventQueue();
        expect(rig.refusal, const RecordRefusal.permission());
        expect(rig.state, 'idle');
      });

      for (final (error, reason) in const [
        (
          CaptureRefused(SoundRefusal.callInProgress),
          RecordRefusal.sound(SoundRefusal.callInProgress),
        ),
        (
          CaptureRefused(SoundRefusal.microphoneTaken),
          RecordRefusal.sound(SoundRefusal.microphoneTaken),
        ),
        (CaptureFailed('broken'), RecordRefusal.failed()),
      ]) {
        row('S-06 (V-18, R-26, B-93)', '$reason is told', () async {
          rig.voice.failNext = error;
          await rig.reach('starting');
          await pumpEventQueue();
          expect(rig.refusal, reason);
          expect(rig.cues, [RecordCue.refused]);
          expect(rig.state, 'idle');
        });
      }

      row('S-07 (V-14, S-05, R-63)', 'a raised start', () async {
        final over = Completer<void>();
        rig
          ..startSound = over.future
          ..session.start(_Rig.owner, raised: true);
        await pumpEventQueue();
        expect(rig.startSounds, cell(0, 1, 0, 0));
        expect(rig.state, cell('held', 'starting', 'held', 'held'));
        over.complete();
        await pumpEventQueue();
        expect(rig.state, 'held');
        expect(rig.cues, [RecordCue.raised]);
        expect(rig.voice.last.claim.output, const SoundOutput.earpiece());
      });

      row('S-08 (R-18, R-19)', 'switching the kind', () async {
        rig.session.switchKind(_Rig.owner, RecordKind.round);
        await pumpEventQueue();
        expect(rig.phase, const RecordPhase.idle(kind: RecordKind.round));
        expect(rig.host.store.kinds[_Rig.owner], RecordKind.round);
      });

      row('S-10 S-29 (R-21)', 'another start is refused', () async {
        await rig.reach('starting');
        expect(rig.session.start('other'), isFalse);
        await pumpEventQueue();
        expect(rig.session.start('other'), isFalse);
        expect(rig.voice.recordings, hasLength(1));
      });

      row('S-11 (R-32, R-37)', 'locked while it starts', () async {
        await rig.reach('starting');
        rig.session.lock();
        await pumpEventQueue();
        expect(rig.state, 'locked');
      });

      for (final (id, intent, cue) in [
        (
          'S-12 (R-21, B-62)',
          (RecordSession session) => session.send(),
          RecordCue.tooShort,
        ),
        (
          'S-12 (R-21, B-62)',
          (RecordSession session) => session.stopToPreview(),
          RecordCue.tooShort,
        ),
        (
          'S-13 (R-30)',
          (RecordSession session) => session.cancel(),
          RecordCue.cancelled,
        ),
      ]) {
        row(id, '${cue.name} while the microphone opens', () async {
          rig.voice.startsByItself = false;
          await rig.reach('starting');
          await pumpEventQueue();
          intent(rig.session);
          expect(rig.state, 'idle');
          expect(rig.cues, [cue]);
          expect(rig.voice.last.state.value.phase, VoiceRecordingPhase.done);
          rig.voice.last.open();
          await pumpEventQueue();
          expect(rig.state, 'idle');
        });
      }

      row('S-14 (V-18, R-24)', 'let go during the prompt', () async {
        final answered = Completer<void>();
        rig.voice
          ..permission = MicrophonePermission.undecided
          ..answersAfter = answered.future;
        await rig.reach('starting');
        await pumpEventQueue();
        rig.session.send();
        answered.complete();
        await pumpEventQueue();
        expect(rig.state, 'idle');
        expect(rig.voice.recordings, isEmpty);
      });

      for (final step in [RecordStartStep.asking, RecordStartStep.opening]) {
        row('S-14', 'taken back as it is told of ${step.name}', () async {
          if (step == RecordStartStep.asking) {
            rig.voice.permission = MicrophonePermission.undecided;
          }
          rig.session.phase.addListener(() {
            if (rig.phase case RecordPhase$Starting(
              step: final now,
            ) when now == step) {
              rig.session.cancel();
            }
          });
          await rig.reach('starting');
          await pumpEventQueue();
          expect(rig.state, 'idle');
          expect(rig.voice.recordings, isEmpty);
          expect(rig.voice.asked, 0);
        });
      }

      row('S-15 (R-39)', 'out of sight while it starts', () async {
        rig.voice.startsByItself = false;
        await rig.reach('starting');
        await pumpEventQueue();
        rig.lifecycle.emit(AppLifecycleState.hidden);
        expect(rig.state, rig.isPhone ? 'idle' : 'starting');
      });

      for (final state in ['held', 'locked', 'paused']) {
        row('S-20 (V-11, R-43)', '$state under the shortest', () async {
          await rig.reach(state, milliseconds: rig.shortest.inMilliseconds - 1);
          rig.session.send();
          await pumpEventQueue();
          expect(rig.state, 'idle');
          expect(rig.cues.last, RecordCue.tooShort);
          expect(rig.host.sender.sent, isEmpty);
          expect(rig.voice.files, isEmpty);
        });

        row('S-21 (V-11, R-43)', '$state at the shortest', () async {
          expect(rig.shortest.inMilliseconds, cell(700, 500, 1000, 500));
          await rig.reach(state, milliseconds: rig.shortest.inMilliseconds);
          rig.session.send();
          await pumpEventQueue();
          expect(rig.host.sender.sent, hasLength(1));
        });
      }

      for (final (id, state, ends) in const [
        ('S-22', 'held', 'idle'),
        ('S-23', 'locked', 'preview'),
      ]) {
        row('$id (V-11, R-44)', '$state for 100 minutes', () async {
          await rig.reach(state);
          rig.record(const Duration(minutes: 100).inMilliseconds - 3001);
          expect(rig.state, state);
          rig.record(1);
          await pumpEventQueue();
          expect(rig.state, cell(state, state, ends, state));
          expect(
            rig.host.sender.sent,
            hasLength(ends == 'idle' ? cell(0, 0, 1, 0) : 0),
          );
        });
      }

      row('S-22 (V-54)', 'the longest, and the host says no', () async {
        rig.host.sendAnswer = const RecordSendAnswer.no();
        await rig.reach('held');
        rig.record(const Duration(minutes: 100).inMilliseconds);
        await pumpEventQueue();
        expect(rig.state, cell('held', 'held', 'preview', 'held'));
      });

      row('S-24 (R-47, R-48)', 'pause and resume, one file', () async {
        await rig.reach('held');
        rig.session.pause();
        expect(rig.state, 'paused');
        await pumpEventQueue();
        rig.session.resume();
        expect(rig.state, 'locked');
        await pumpEventQueue();
        expect(rig.voice.recordings, hasLength(1));
      });

      row('S-25 (R-36)', 'a stop is paused until the take is there', () async {
        await rig.reach('locked');
        rig.session.stopToPreview();
        expect(rig.state, 'paused');
        await pumpEventQueue();
        expect(rig.state, 'preview');
        expect(rig.cues.last, RecordCue.stopped);
        expect(rig.isKept, rig.isPhone);
      });

      for (final cause in [VoicePause.soundLost, VoicePause.deviceLost]) {
        for (final state in ['held', 'locked']) {
          row('S-26 (V-07, R-39, R-65)', '$state, ${cause.name}', () async {
            await rig.reach(state);
            rig.voice.last.interrupt(cause);
            await pumpEventQueue();
            expect(rig.state, 'preview');
            expect(rig.isKept, rig.isPhone);
          });
        }
      }

      row('S-27 (V-07, V-11)', 'the sound is taken too early', () async {
        await rig.reach('held', milliseconds: 100);
        rig.voice.last.interrupt();
        await pumpEventQueue();
        expect(rig.state, 'idle');
        expect(rig.cues.last, RecordCue.tooShort);
      });

      for (final state in ['held', 'locked', 'paused']) {
        row('S-28 (V-10, R-39)', '$state, out of sight', () async {
          await rig.reach(state);
          rig.lifecycle.emitAll([
            AppLifecycleState.inactive,
            AppLifecycleState.hidden,
            AppLifecycleState.paused,
          ]);
          await pumpEventQueue();
          expect(rig.state, rig.isPhone ? 'preview' : state);
          expect(rig.isKept, rig.isPhone);
        });
      }

      final (keeps, pauses, discards) = (
        RecordLeave.mayLeave,
        RecordLeave.asksToPause,
        RecordLeave.asksToDiscard,
      );
      for (final (id, state, answer) in [
        ('S-30', 'held', cell(keeps, pauses, discards, discards)),
        ('S-31', 'locked', cell(discards, pauses, discards, discards)),
        ('S-32', 'paused', cell(keeps, keeps, discards, discards)),
        ('S-32', 'preview', cell(keeps, keeps, discards, discards)),
      ]) {
        row('$id (V-10, R-38, R-59)', 'Back from $state', () async {
          await rig.reach(state);
          expect(rig.session.leave(_Rig.owner), answer);
          await pumpEventQueue();
          expect(rig.state, answer == keeps ? 'idle' : state);
          if (answer == keeps) expect(rig.isKept, isTrue);
        });

        row('S-33 (V-10, R-38, R-59)', '$state, and gone', () async {
          await rig.reach(state);
          expect(rig.session.leave(_Rig.owner, mayAsk: false), keeps);
          expect(rig.state, 'idle');
          await pumpEventQueue();
          expect(rig.isKept, rig.isPhone);
          expect(rig.voice.files, hasLength(rig.isPhone ? 1 : 0));
        });
      }

      row('S-34 (R-38)', 'nothing to lose', () async {
        expect(rig.session.leave(_Rig.owner), keeps);
        await rig.reach('finishing');
        expect(rig.session.leave(_Rig.owner), keeps);
        expect(rig.session.leave('other'), keeps);
        expect(rig.state, 'finishing');
      });

      row('S-40 (R-47, R-48)', 'recording on from the preview', () async {
        await rig.reach('preview');
        final old = (rig.phase as RecordPhase$Preview).take;
        rig.session.resume();
        expect(rig.state, 'locked');
        await pumpEventQueue();
        expect(rig.cues.last, RecordCue.resumed);
        rig
          ..record(1000)
          ..session.stopToPreview();
        await pumpEventQueue();
        final take = (rig.phase as RecordPhase$Preview).take;
        expect(take.duration, const Duration(seconds: 4));
        expect(rig.voice.files, {take.path}, reason: 'the old one is gone');
        expect(take.path, isNot(old.path));
        expect(rig.host.store.takes[_Rig.owner], rig.isPhone ? take : null);
      });

      for (final (from, back) in const [
        ('paused', 'paused'),
        ('preview', 'preview'),
      ]) {
        row('S-41 (R-21)', 'a pause while $from resumes', () async {
          await rig.reach(from);
          rig.voice.startsByItself = false;
          rig.session
            ..resume()
            ..pause();
          await pumpEventQueue();
          expect(rig.state, back);
          rig.voice.startsByItself = true;
          rig.session.send();
          await pumpEventQueue();
          expect(
            rig.host.sender.sent.single.$2.duration,
            const Duration(seconds: 3),
          );
        });

        row('S-42 (R-26)', 'a resume refused from $from', () async {
          await rig.reach(from);
          final before = rig.phase;
          rig.voice.failNext = const CaptureRefused(
            SoundRefusal.callInProgress,
          );
          rig.session.resume();
          await pumpEventQueue();
          expect(
            rig.refusal,
            const RecordRefusal.sound(SoundRefusal.callInProgress),
          );
          expect(rig.phase, before);
          rig.session.resume();
          await pumpEventQueue();
          expect(rig.state, 'locked');
        });
      }

      const cut = RecordTrim(Duration(seconds: 1), Duration(seconds: 2));

      row('S-43 (R-55, R-56, B-61)', 'recording on after a trim', () async {
        await rig.reach('preview');
        rig.session
          ..trim(cut)
          ..resume();
        await pumpEventQueue();
        // The web cuts nothing.
        expect(rig.voice.last.onto?.trim, cell(cut, cut, cut, null));
        rig
          ..record(1000)
          ..session.stopToPreview();
        await pumpEventQueue();
        final take = (rig.phase as RecordPhase$Preview).take;
        expect(take.duration.inSeconds, cell(2, 2, 2, 4));
        expect(take.trim, isNull);
      });

      row('S-44 (R-55)', 'a trimmed take is sent cut', () async {
        await rig.reach('preview');
        rig.session
          ..trim(cut)
          ..send();
        await pumpEventQueue();
        final take = rig.host.sender.sent.single.$2;
        expect(take.duration.inSeconds, cell(1, 1, 1, 3));
        expect(rig.voice.files, {take.path});
      });

      row('S-44 (R-55, B-06)', 'a cut that fails loses nothing', () async {
        if (platform == SoundPlatform.web) return;
        await rig.reach('preview');
        rig.voice.failNextCut = const CaptureFailed('full');
        rig.session
          ..trim(cut)
          ..send();
        await pumpEventQueue();
        expect((rig.phase as RecordPhase$Preview).take.trim, cut);
        expect(rig.host.sender.sent, isEmpty);
      });

      row('S-45 (V-10, R-59)', 'the owner comes back', () async {
        await rig.reach('locked');
        rig.session.leave(_Rig.owner, mayAsk: false);
        // At once: the take is still on its way to the store.
        await rig.session.restore(_Rig.owner);
        expect(rig.state, rig.isPhone ? 'preview' : 'idle');
        if (!rig.isPhone) return;
        rig.session.resume();
        await pumpEventQueue();
        rig
          ..record(1000)
          ..session.send();
        await pumpEventQueue();
        expect(
          rig.host.sender.sent.single.$2.duration,
          const Duration(seconds: 4),
        );
        expect(rig.isKept, isFalse);
      });

      row('S-50 (R-41, B-13, B-94)', 'finishing hears nothing', () async {
        await rig.reach('finishing');
        expect(rig.session.start('other'), isFalse);
        rig.voice.last.interrupt();
        rig.lifecycle.emit(AppLifecycleState.paused);
        rig.session
          ..stopToPreview()
          ..pause()
          ..resume()
          ..cancel();
        await pumpEventQueue();
        expect(rig.state, 'finishing');
        rig.gate.complete();
        await pumpEventQueue();
        expect(rig.host.sender.sent, hasLength(1));
        expect(rig.state, 'idle');
      });

      row('S-51 (R-42)', 'the host did not take it', () async {
        rig.host.sender.takesEverything = false;
        await rig.reach('locked');
        rig.session.send();
        await pumpEventQueue();
        expect(rig.state, 'preview');
        expect(rig.isKept, rig.isPhone);
      });

      for (final state in ['held', 'locked', 'paused', 'preview']) {
        for (final decision in [true, false]) {
          row(
            'S-52 (V-54, R-42, R-61)',
            '$state waits for $decision',
            () async {
              await rig.reach(state);
              final answer = Completer<bool>();
              rig.host.sendAnswer = RecordSendAnswer.wait(answer.future);
              rig.session.send();
              await pumpEventQueue();
              expect(rig.state, 'finishing');
              expect(
                rig.voice.last.state.value.phase,
                VoiceRecordingPhase.done,
              );
              answer.complete(decision);
              await pumpEventQueue();
              expect(rig.state, decision ? 'idle' : 'preview');
              expect(rig.host.sender.sent, hasLength(decision ? 1 : 0));
            },
          );
        }

        row('S-53 (V-54, R-23)', '$state, the host says no', () async {
          await rig.reach(state);
          rig.host.sendAnswer = const RecordSendAnswer.no();
          rig.session.send();
          await pumpEventQueue();
          expect(rig.state, state);
        });
      }

      row('S-60 (V-17, R-57, R-58)', 'view once', () async {
        await rig.reach('locked');
        rig.session
          ..setViewOnce(viewOnce: true)
          ..stopToPreview();
        await pumpEventQueue();
        rig.session.resume();
        await pumpEventQueue();
        rig.session.send();
        await pumpEventQueue();
        expect(rig.host.sender.sent.single.$2.viewOnce, isTrue);
        await rig.reach('locked');
        final RecordPhase$RecordingLocked(:recording) =
            rig.phase as RecordPhase$RecordingLocked;
        expect(recording.viewOnce, isFalse);
      });

      row('S-61 (V-55, R-60)', 'hints', () async {
        expect(
          rig.session.skin.hints,
          cell(
            {
              RecordHint.hold: null,
              RecordHint.lock: 3,
              RecordHint.pause: 3,
              RecordHint.viewOnce: 3,
              RecordHint.trim: 1,
            },
            {
              RecordHint.hold: null,
              RecordHint.pause: 3,
              RecordHint.viewOnce: null,
              RecordHint.trim: 1,
            },
            {RecordHint.kind: null, RecordHint.viewOnce: null},
            <RecordHint, int?>{},
          ),
        );
      });

      row('S-62 (V-16, R-49)', 'the preview in the bar', () async {
        expect(rig.session.skin.previewInBar, cell(false, false, true, false));
      });
    });
  }

  test('a copy of a policy takes a limit away', () {
    expect(
      RecordSessionPolicy.desktop.copyWith(longest: () => null).longest,
      isNull,
    );
    expect(RecordSessionPolicy.desktop.copyWith().longest, isNotNull);
    final voice = VoiceRecordPolicy.android.copyWith(
      startDelayAfterSound: () => null,
    );
    expect(voice.startDelayAfterSound, isNull);
  });

  group('CaptureRecordSession', () {
    late _Rig rig;

    setUp(() => rig = _Rig(SoundPlatform.android));
    tearDown(() => rig.dispose());

    test('a cancelled recording is not told as refused', () async {
      final rig = _Rig(SoundPlatform.android);
      addTearDown(rig.dispose);
      await rig.reach('locked');
      rig.session.cancel();
      await pumpEventQueue();
      expect(rig.refusal, isNull);
      expect(rig.cues.last, RecordCue.cancelled);
      expect(rig.cues, isNot(contains(RecordCue.refused)));
    });

    test('a round video is refused, not recorded as a voice', () async {
      rig.session.switchKind(_Rig.owner, RecordKind.round);
      await rig.reach('starting');
      await pumpEventQueue();
      expect(rig.refusal, const RecordRefusal.failed());
      expect(rig.phase, const RecordPhase.idle(kind: RecordKind.round));
      expect(rig.voice.recordings, isEmpty);
    });

    test('a recording that breaks down is told', () async {
      await rig.reach('locked');
      rig.voice.failNextStop = const CaptureFailed('full');
      rig.session.stopToPreview();
      await pumpEventQueue();
      expect(rig.refusal, const RecordRefusal.failed());
      expect(rig.state, 'idle');
    });

    test('one that goes on from a take and breaks down leaves '
        'the take', () async {
      await rig.reach('preview');
      final before = rig.phase;
      rig.session.resume();
      await pumpEventQueue();
      rig.record(1000);
      rig.voice.failNextStop = const CaptureFailed('full');
      rig.session.send();
      await pumpEventQueue();
      expect(rig.refusal, const RecordRefusal.failed());
      expect(rig.phase, before);
      expect(rig.voice.files, hasLength(1));
    });

    test('a store that fails does not hold the session up', () async {
      final session = CaptureRecordSession(
        voice: rig.voice,
        store: _BrokenStore(),
        sender: rig.host.sender,
        policy: RecordSessionPolicy.android,
        createPath: (_) => '/broken',
      );
      addTearDown(session.dispose);
      session.start('a');
      await pumpEventQueue();
      rig.record(3000);
      session.stopToPreview();
      await pumpEventQueue();
      expect(session.phase.value, isA<RecordPhase$Preview>());
      session.send();
      await pumpEventQueue();
      expect(session.phase.value, isA<RecordPhase$Idle>());
    });

    test('cancelled as it stops, it leaves no file', () async {
      await rig.reach('locked');
      rig.session
        ..stopToPreview()
        ..cancel();
      await pumpEventQueue();
      expect(rig.voice.files, isEmpty);
      expect(rig.isKept, isFalse);
    });

    test('disposed, it frees the microphone', () async {
      await rig.reach('held');
      await rig.session.dispose();
      expect(rig.voice.last.state.value.phase, VoiceRecordingPhase.done);
      expect(rig.voice.files, isEmpty);
    });

    group('disposed with a take that is on its way out', () {
      Set<String> kept() => {
        for (final take in rig.host.store.takes.values) take.path,
      };

      test('keeps it when it was not taken', () async {
        await rig.reach('finishing');
        rig.host.sender.takesEverything = false;
        await rig.session.dispose();
        expect(kept(), rig.voice.files);
        expect(rig.voice.files, hasLength(1));
        rig.gate.complete();
        await pumpEventQueue();
        expect(kept(), rig.voice.files);
        expect(rig.voice.files, hasLength(1));
      });

      test('forgets it when it was taken after all', () async {
        await rig.reach('finishing');
        await rig.session.dispose();
        rig.gate.complete();
        await pumpEventQueue();
        expect(rig.host.sender.sent, hasLength(1));
        expect(rig.isKept, isFalse);
        expect(rig.voice.files, {rig.host.sender.sent.single.$2.path});
      });

      test('leaves the take of a session after it alone', () async {
        await rig.reach('finishing');
        await rig.session.dispose();
        const other = RecordedTake(
          path: '/other',
          kind: RecordKind.voice,
          duration: Duration(seconds: 1),
          waveform: [],
        );
        rig.host.store.takes[_Rig.owner] = other;
        rig.gate.complete();
        await pumpEventQueue();
        expect(kept(), {'/other'});
      });

      test(
        'keeps it, with its view once, when it was not even finished',
        () async {
          await rig.reach('locked');
          rig.session
            ..setViewOnce(viewOnce: true)
            ..send();
          await rig.session.dispose();
          expect(kept(), rig.voice.files);
          expect(rig.host.store.takes.values.single.viewOnce, isTrue);
          expect(rig.host.sender.sent, isEmpty);
        },
      );

      test('keeps one that was stopped and not in its preview yet', () async {
        await rig.reach('locked');
        rig.session.stopToPreview();
        await rig.session.dispose();
        expect(kept(), rig.voice.files);
        expect(rig.voice.files, hasLength(1));
      });

      test('leaves no file of its cut', () async {
        await rig.reach('preview');
        rig.session.trim(
          const RecordTrim(Duration(seconds: 1), Duration(seconds: 3)),
        );
        await pumpEventQueue();
        rig.session.send();
        await rig.session.dispose();
        await pumpEventQueue();
        expect(rig.host.sender.sent, isEmpty);
        expect(kept(), rig.voice.files);
        expect(rig.voice.files, hasLength(1));
      });

      test('deletes it where takes are not kept', () async {
        final rig = _Rig(
          SoundPlatform.android,
          policy: RecordSessionPolicy.android.copyWith(keepsTakes: false),
        );
        await rig.reach('finishing');
        rig.host.sender.takesEverything = false;
        await rig.dispose();
        rig.gate.complete();
        await pumpEventQueue();
        expect(rig.isKept, isFalse);
        expect(rig.voice.files, isEmpty);
      });
    });

    group('reports, with the error,', () {
      late RecordingDiagnostics events;
      setUp(() => events = RecordingDiagnostics.install());

      void expectOne(MpxEventLevel level, RecordOp op, Object error) {
        expect(events.events, [isMpxEvent(level: level, op: op, error: error)]);
        expect(events.events.single.stackTrace, isNotNull);
      }

      test('a start that broke down, and none that was refused', () async {
        rig.voice.failNext = const CaptureRefused(SoundRefusal.callInProgress);
        await rig.reach('starting');
        await pumpEventQueue();
        expect(events.events, isEmpty);
        rig.voice.failNext = const CaptureFailed('broken');
        await rig.reach('starting');
        await pumpEventQueue();
        expectOne(
          MpxEventLevel.error,
          RecordOp.notStarted,
          isA<CaptureFailed>(),
        );
      });

      test(
        'a recording that broke down, and none that was cancelled',
        () async {
          await rig.reach('locked');
          rig.session
            ..stopToPreview()
            ..cancel();
          await pumpEventQueue();
          expect(events.events, isEmpty);
          await rig.reach('locked');
          rig.voice.failNextStop = const CaptureFailed('full');
          rig.session.stopToPreview();
          await pumpEventQueue();
          expectOne(
            MpxEventLevel.error,
            RecordOp.takeLost,
            isA<CaptureFailed>(),
          );
        },
      );

      test('a take whose cut failed, and none the host refused', () async {
        await rig.reach('preview');
        rig.host.sender.takesEverything = false;
        rig.session.send();
        await pumpEventQueue();
        expect(events.events, isEmpty);
        rig.session.trim(
          const RecordTrim(Duration(seconds: 1), Duration(seconds: 3)),
        );
        await pumpEventQueue();
        rig.voice.failNextCut = const CaptureFailed('full');
        rig.session.send();
        await pumpEventQueue();
        expectOne(
          MpxEventLevel.warning,
          RecordOp.notSent,
          isA<CaptureFailed>(),
        );
      });

      test('a take the store did not keep', () async {
        final session = CaptureRecordSession(
          voice: rig.voice,
          store: _BrokenStore(),
          sender: rig.host.sender,
          policy: RecordSessionPolicy.android,
          createPath: (_) => '/broken',
        );
        addTearDown(session.dispose);
        session.start('a');
        await pumpEventQueue();
        rig.record(3000);
        session.stopToPreview();
        await pumpEventQueue();
        expectOne(MpxEventLevel.error, RecordOp.notKept, isStateError);
      });
    });
  });
}

final class _BrokenStore implements RecordTakeStore {
  @override
  Future<RecordedTake?> read(Object ownerKey) async => null;

  @override
  Future<void> write(Object ownerKey, RecordedTake take) async =>
      throw StateError('full');

  @override
  Future<void> delete(Object ownerKey) async => throw StateError('full');

  @override
  Future<RecordKind?> readKind(Object ownerKey) async => null;

  @override
  Future<void> writeKind(Object ownerKey, RecordKind kind) async {}
}

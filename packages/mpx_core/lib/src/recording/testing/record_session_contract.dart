import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/recording/record_camera.dart';
import 'package:mpx_core/src/recording/record_phase.dart';
import 'package:mpx_core/src/recording/record_playback.dart';
import 'package:mpx_core/src/recording/record_seams.dart';
import 'package:mpx_core/src/recording/record_session.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';
import 'package:mpx_core/src/recording/testing/fake_record_sender.dart';
import 'package:mpx_core/src/recording/testing/fake_record_take_store.dart';

/// The host's side of a [RecordSession] contract run: hand it to the session
/// under test.
base class RecordSessionHost {
  /// The store the session must use.
  final FakeRecordTakeStore store = FakeRecordTakeStore();

  /// The sender the session must use.
  final FakeRecordSender sender = FakeRecordSender();

  /// What [rules] answers to a start.
  bool allowsStart = true;

  /// What [rules] answers to a send.
  RecordSendAnswer sendAnswer = const RecordSendAnswer.send();

  /// The rules the session must use. View once is offered.
  late final RecordRules rules = RecordRules(
    mayStart: (_, _) => allowsStart,
    maySend: (_, _) => sendAnswer,
    offersViewOnce: (_, _) => true,
  );
}

/// What a [RecordSession] contract run needs besides the session.
final class RecordSessionHarness {
  /// Creates a harness around [session].
  const RecordSessionHarness({
    required this.session,
    required this.record,
    required this.refuseNext,
    this.listen,
    this.refuseNextPlay,
    this.askNext,
    this.answer,
    this.shortest,
    this.knowsCamera = false,
    this.settle = pumpEventQueue,
    this.dispose,
  });

  /// The session under test, in idle.
  final RecordSession session;

  /// Lets this much be recorded while the session records.
  final FutureOr<void> Function(Duration time) record;

  /// Makes the recorder fail the next start or resume.
  final void Function() refuseNext;

  /// Lets this much of a preview be heard while it plays; null when the session
  /// has nothing to play a take with.
  final FutureOr<void> Function(Duration time)? listen;

  /// Makes the next play be refused. Given with [listen].
  final void Function()? refuseNextPlay;

  /// Makes the next start ask the person for access and wait for [answer]; null
  /// when a session never asks.
  final void Function()? askNext;

  /// What the person says to the question of [askNext]. Given with it.
  final void Function({required bool allowed})? answer;

  /// The shortest recording the session keeps; null when it keeps any.
  final Duration? shortest;

  /// Whether the session knows the camera of a round video before it is open.
  final bool knowsCamera;

  /// Lets the session's work run.
  final Future<void> Function() settle;

  /// Releases what the harness made besides [session].
  final FutureOr<void> Function()? dispose;
}

/// The contract every [RecordSession] meets; see its documentation.
///
/// Thresholds, limits and what a platform does on leaving are a session's
/// own table, and not part of it.
abstract final class RecordSessionContract {
  /// Runs it as a test group. [create] builds a fresh session over the host
  /// it is given, for each test.
  static void run(
    FutureOr<RecordSessionHarness> Function(RecordSessionHost host) create,
  ) {
    group('RecordSession contract', () {
      const owner = 'owner';
      const other = 'other';
      const some = Duration(seconds: 3);
      late RecordSessionHost host;
      late RecordSessionHarness harness;
      late RecordSession session;
      late List<RecordPhase> phases;
      late List<RecordCue> cues;

      setUp(() async {
        host = RecordSessionHost();
        harness = await create(host);
        session = harness.session;
        phases = [];
        cues = [];
        session.phase.addListener(() => phases.add(session.phase.value));
        session.cues.listen(cues.add);
      });
      tearDown(() async {
        await session.dispose();
        await harness.dispose?.call();
      });

      T phaseAs<T extends RecordPhase>() {
        expect(session.phase.value, isA<T>());
        return session.phase.value as T;
      }

      /// Whether the preview says that nothing goes on from it, which skips
      /// the test.
      bool cannotRecordOn() {
        if (session.phase.value case RecordPhase$Preview(canRecordOn: false)) {
          markTestSkipped('cannot record on');
          return true;
        }
        return false;
      }

      /// Whether the preview offers no cut, which skips the test.
      bool cannotTrim() {
        if (phaseAs<RecordPhase$Preview>().trimRules != null) return false;
        markTestSkipped('cannot be cut');
        return true;
      }

      Future<void> startHeld() async {
        expect(session.start(owner), isTrue);
        await harness.settle();
        await harness.record(some);
        await harness.settle();
      }

      Future<void> startLocked() async {
        await startHeld();
        session.lock();
        await harness.settle();
      }

      Future<RecordedTake> toPreview() async {
        await startLocked();
        session.stopToPreview();
        await harness.settle();
        return phaseAs<RecordPhase$Preview>().take;
      }

      test(
        'starts through starting, for its owner and the kind of idle',
        () async {
          final kind = phaseAs<RecordPhase$Idle>().kind;
          expect(session.start(owner), isTrue);
          expect(
            session.phase.value,
            RecordPhase.starting(ownerKey: owner, kind: kind),
          );
          await harness.settle();

          final RecordPhase$RecordingHeld(:recording) = phaseAs();
          expect(recording.ownerKey, owner);
          expect(recording.kind, kind);
          expect(recording.viewOnce, isFalse);
          expect(cues, [RecordCue.started]);
        },
      );

      test('a start says how far it is, forward only, and opens the device '
          'last', () async {
        session.start(owner);
        await harness.settle();
        phaseAs<RecordPhase$RecordingHeld>();
        final steps = [
          for (final phase in phases.whereType<RecordPhase$Starting>())
            phase.step,
        ];
        expect(steps.first, RecordStartStep.checking);
        expect(steps.last, RecordStartStep.opening);
        expect(steps, [...steps]..sort((a, b) => a.index - b.index));
        expect(
          steps,
          isNot(contains(RecordStartStep.asking)),
          reason: 'nobody was asked',
        );
      });

      group('asking the person', () {
        RecordStartStep step() => phaseAs<RecordPhase$Starting>().step;

        /// Whether the session never asks, which skips the test. Else a start
        /// waits for the answer.
        Future<bool> neverAsks() async {
          if (harness.askNext case final askNext?) {
            askNext();
            session.start(owner);
            await harness.settle();
            return false;
          }
          markTestSkipped('never asks');
          return true;
        }

        test('is a step of its own, until the answer', () async {
          if (await neverAsks()) return;
          expect(step(), RecordStartStep.asking);
          expect(cues, isEmpty);
          phases.clear();
          harness.answer!(allowed: true);
          await harness.settle();
          expect(
            phases.whereType<RecordPhase$Starting>().map((phase) => phase.step),
            everyElement(RecordStartStep.opening),
          );
          // Some platforms want the button pressed again after the question.
          expect(
            session.phase.value,
            anyOf(isA<RecordPhase$RecordingHeld>(), isA<RecordPhase$Idle>()),
          );
          expect(phases.whereType<RecordPhase$Refused>(), isEmpty);
        });

        test('a no is a refusal', () async {
          if (await neverAsks()) return;
          harness.answer!(allowed: false);
          await harness.settle();
          expect(
            phases.whereType<RecordPhase$Refused>().single.reason,
            const RecordRefusal.permission(),
          );
          phaseAs<RecordPhase$Idle>();
        });

        test('an answer after a cancel starts nothing', () async {
          if (await neverAsks()) return;
          session.cancel();
          phaseAs<RecordPhase$Idle>();
          phases.clear();
          harness.answer!(allowed: true);
          await harness.settle();
          expect(phases, isEmpty);
        });
      });

      test('a recording says how long it is and how loud', () async {
        await startHeld();
        final RecordPhase$RecordingHeld(:recording) = phaseAs();
        expect(recording.elapsed, some);
        expect(recording.level, inInclusiveRange(0, 1));
        expect(
          recording.waveform,
          everyElement(inInclusiveRange(0, RecordedTake.highestPeak)),
        );
        expect(
          recording.waveform.length,
          lessThanOrEqualTo(RecordedTake.peaks),
        );
      });

      test('there is one recording at a time', () async {
        expect(session.start(owner), isTrue);
        expect(session.start(other), isFalse);
        await harness.settle();
        expect(session.start(other), isFalse);
        expect(session.phase.value.ownerKey, owner);
      });

      test('a start by raising the phone has its own cue', () async {
        session.start(owner, raised: true);
        await harness.settle();
        expect(cues, [RecordCue.raised]);
      });

      test(
        'a refused start is told with its reason and ends in idle',
        () async {
          harness.refuseNext();
          session.start(owner);
          await harness.settle();

          expect(phases.skipWhile((phase) => phase is RecordPhase$Starting), [
            isA<RecordPhase$Refused>().having(
              (phase) => phase.ownerKey,
              'ownerKey',
              owner,
            ),
            isA<RecordPhase$Idle>(),
          ]);
          expect(cues, [RecordCue.refused]);
          expect(session.start(owner), isTrue, reason: 'the next one may work');
        },
      );

      test('the host may forbid a start', () async {
        host.allowsStart = false;
        session.start(owner);
        await harness.settle();

        expect(
          phases.whereType<RecordPhase$Refused>().single.reason,
          const RecordRefusal.notAllowed(),
        );
        phaseAs<RecordPhase$Idle>();
      });

      test('locks, also before it records', () async {
        await startLocked();
        phaseAs<RecordPhase$RecordingLocked>();
        expect(cues, [RecordCue.started, RecordCue.locked]);
        session.cancel();
        await harness.settle();

        session
          ..start(owner)
          ..lock();
        await harness.settle();
        phaseAs<RecordPhase$RecordingLocked>();
      });

      test('pauses, and goes on locked in the same take', () async {
        await startHeld();
        session.pause();
        await harness.settle();
        expect(phaseAs<RecordPhase$Paused>().recording.elapsed, some);

        session.resume();
        await harness.settle();
        await harness.record(some);
        await harness.settle();
        final RecordPhase$RecordingLocked(:recording) = phaseAs();
        expect(recording.elapsed, some * 2);
        expect(cues, [RecordCue.started, RecordCue.paused, RecordCue.resumed]);
      });

      for (final from in ['paused', 'preview']) {
        test('going on from $from may be refused, and loses nothing', () async {
          await startLocked();
          from == 'paused' ? session.pause() : session.stopToPreview();
          await harness.settle();
          if (cannotRecordOn()) return;
          final before = session.phase.value;
          phases.clear();
          harness.refuseNext();
          session.resume();
          await harness.settle();

          expect(phases.whereType<RecordPhase$Refused>(), hasLength(1));
          expect(phases.last, before);
          expect(cues.last, RecordCue.refused);
          session.send();
          await harness.settle();
          expect(host.sender.sent.single.$2.duration, some);
        });

        for (final end in ['pause', 'send']) {
          test('a $end right after going on from $from holds', () async {
            await startLocked();
            from == 'paused' ? session.pause() : session.stopToPreview();
            await harness.settle();
            if (cannotRecordOn()) return;
            session.resume();
            phaseAs<RecordPhase$RecordingLocked>();
            end == 'pause' ? session.pause() : session.send();
            await harness.settle();
            if (end == 'pause') {
              expect(session.phase.value.ownerKey, owner);
              expect(
                session.phase.value,
                anyOf(isA<RecordPhase$Paused>(), isA<RecordPhase$Preview>()),
              );
              session.send();
              await harness.settle();
            }
            expect(host.sender.sent.single.$2.duration, some);
          });
        }
      }

      for (final then in ['sent', 'thrown away', 'recorded on']) {
        test('one just stopped can be $then at once', () async {
          await startLocked();
          session.stopToPreview();
          switch (then) {
            case 'sent':
              session.send();
              await harness.settle();
              expect(host.sender.sent.single.$2.duration, some);
            case 'thrown away':
              session.cancel();
              await harness.settle();
              phaseAs<RecordPhase$Idle>();
              expect(host.sender.sent, isEmpty);
              expect(host.store.takes, isEmpty);
            default:
              session.resume();
              await harness.settle();
              if (cannotRecordOn()) return;
              await harness.record(some);
              await harness.settle();
              expect(
                phaseAs<RecordPhase$RecordingLocked>().recording.elapsed,
                some * 2,
              );
          }
        });
      }

      test('ends into a preview that can be cut and recorded on', () async {
        final take = await toPreview();
        expect(take.duration, some);
        expect(take.trim, isNull);
        expect(cues.last, RecordCue.stopped);

        const range = RecordTrim(Duration(seconds: 1), Duration(seconds: 3));
        final isOffered = phaseAs<RecordPhase$Preview>().trimRules != null;
        session.trim(range);
        await harness.settle();
        expect(
          phaseAs<RecordPhase$Preview>().take.trim,
          isOffered ? range : isNull,
        );
        session.trim(null);
        await harness.settle();
        expect(phaseAs<RecordPhase$Preview>().take.trim, isNull);
        session.pausePreview();
        await harness.settle();

        final before = phaseAs<RecordPhase$Preview>();
        session.resume();
        await harness.settle();
        if (!before.canRecordOn) return expect(session.phase.value, before);
        await harness.record(some);
        await harness.settle();
        expect(
          phaseAs<RecordPhase$RecordingLocked>().recording.elapsed,
          some * 2,
        );
      });

      final ways = {
        'held': startHeld,
        'locked': startLocked,
        'paused': () async {
          await startLocked();
          session.pause();
          await harness.settle();
        },
        'preview': toPreview,
      };
      for (final MapEntry(key: from, value: reach) in ways.entries) {
        test('sends from $from, once', () async {
          await reach();
          session
            ..send()
            ..send();
          expect(
            session.phase.value,
            isA<RecordPhase$Finishing>().having(
              (phase) => phase.ownerKey,
              'ownerKey',
              owner,
            ),
          );
          await harness.settle();

          phaseAs<RecordPhase$Idle>();
          final (key, take) = host.sender.sent.single;
          expect(key, owner);
          expect(take.duration, some);
          expect(cues.last, RecordCue.sent);
          expect(host.store.takes, isEmpty);
        });

        test('is thrown away from $from', () async {
          await reach();
          session.cancel();
          await harness.settle();

          phaseAs<RecordPhase$Idle>();
          expect(host.sender.sent, isEmpty);
          expect(host.store.takes, isEmpty);
          expect(
            cues.last,
            from == 'preview' ? RecordCue.previewDeleted : RecordCue.cancelled,
          );
        });
      }

      test('a cancel while it starts leaves nothing', () async {
        session
          ..start(owner)
          ..cancel();
        await harness.settle();
        phaseAs<RecordPhase$Idle>();
        expect(cues, isNot(contains(RecordCue.started)));
      });

      final ends = {
        'sent': (RecordSession session) => session.send(),
        'stopped': (RecordSession session) => session.stopToPreview(),
      };
      for (final MapEntry(key: how, value: end) in ends.entries) {
        test('one $how while it starts was too short', () async {
          session.start(owner);
          end(session);
          phaseAs<RecordPhase$Idle>();
          await harness.settle();
          phaseAs<RecordPhase$Idle>();
          expect(cues, [RecordCue.tooShort]);
          expect(host.sender.sent, isEmpty);
          expect(host.store.takes, isEmpty);
          expect(session.start(owner), isTrue);
        });
      }

      test('a finishing recording hears nothing more', () async {
        await startLocked();
        final gate = Completer<void>();
        host.sender.gate = gate.future;
        session
          ..send()
          ..cancel()
          ..stopToPreview()
          ..pause();
        expect(session.start(other), isFalse);
        await harness.settle();
        phaseAs<RecordPhase$Finishing>();
        gate.complete();
        await harness.settle();
        expect(host.sender.sent, hasLength(1));
        phaseAs<RecordPhase$Idle>();
      });

      test('a cut take is sent cut', () async {
        await toPreview();
        if (cannotTrim()) return;
        session
          ..trim(const RecordTrim(Duration(seconds: 1), Duration(seconds: 3)))
          ..send();
        await harness.settle();
        final (_, take) = host.sender.sent.single;
        expect(take.trim, isNull);
        expect(take.duration, const Duration(seconds: 2));
      });

      test('a take the host did not take is in its preview again', () async {
        await startLocked();
        host.sender.takesEverything = false;
        session.send();
        await harness.settle();
        expect(phaseAs<RecordPhase$Preview>().take.duration, some);
        expect(cues, isNot(contains(RecordCue.sent)));
      });

      test('a send the host forbids changes nothing', () async {
        await startLocked();
        final before = session.phase.value;
        host.sendAnswer = const RecordSendAnswer.no();
        session.send();
        await harness.settle();
        expect(session.phase.value, before);
        expect(host.sender.sent, isEmpty);
      });

      for (final decision in [true, false]) {
        test('stops and waits for a decision, which is '
            '${decision ? 'yes' : 'no'}', () async {
          await startLocked();
          final answer = Completer<bool>();
          host.sendAnswer = RecordSendAnswer.wait(answer.future);
          session.send();
          await harness.settle();
          phaseAs<RecordPhase$Finishing>();
          expect(host.sender.sent, isEmpty);

          answer.complete(decision);
          await harness.settle();
          if (decision) {
            phaseAs<RecordPhase$Idle>();
            expect(host.sender.sent, hasLength(1));
          } else {
            expect(phaseAs<RecordPhase$Preview>().take.duration, some);
            expect(host.sender.sent, isEmpty);
          }
        });
      }

      test('one too short is not kept', () async {
        final shortest = harness.shortest;
        if (shortest == null) return markTestSkipped('keeps any length');
        session.start(owner);
        await harness.settle();
        await harness.record(shortest ~/ 2);
        session.send();
        await harness.settle();
        phaseAs<RecordPhase$Idle>();
        expect(cues.last, RecordCue.tooShort);
        expect(host.sender.sent, isEmpty);
      });

      test('the kind changes only in idle, and is remembered', () async {
        final kind = session.phase.value.kind;
        final next = RecordKind.values.firstWhere((value) => value != kind);
        session.switchKind(owner, next);
        await harness.settle();
        expect(session.phase.value, RecordPhase.idle(kind: next));
        expect(host.store.kinds[owner], next);
        expect(cues, [RecordCue.kindSwitched]);

        session
          ..switchKind(owner, kind)
          ..start(owner);
        await harness.settle();
        session.switchKind(owner, next);
        await harness.settle();
        phaseAs<RecordPhase$RecordingHeld>();
        expect(session.phase.value.kind, kind);
        expect(host.store.kinds[owner], kind);
      });

      test('an owner that comes back has its kind', () async {
        final next = RecordKind.values.firstWhere(
          (value) => value != session.phase.value.kind,
        );
        host.store.kinds[owner] = next;
        await session.restore(owner);
        expect(session.phase.value, RecordPhase.idle(kind: next));
      });

      test('view once is kept across a pause, sent, and off again', () async {
        await startLocked();
        session.setViewOnce(viewOnce: true);
        await harness.settle();
        expect(
          phaseAs<RecordPhase$RecordingLocked>().recording.viewOnce,
          isTrue,
        );
        session.pause();
        await harness.settle();
        session.resume();
        await harness.settle();
        session.stopToPreview();
        await harness.settle();
        expect(phaseAs<RecordPhase$Preview>().take.viewOnce, isTrue);
        session.send();
        await harness.settle();
        expect(host.sender.sent.single.$2.viewOnce, isTrue);

        await startHeld();
        expect(
          phaseAs<RecordPhase$RecordingHeld>().recording.viewOnce,
          isFalse,
        );
      });

      test('leaving loses nothing: it asks, or keeps the take for the '
          'return', () async {
        await startLocked();
        final before = session.phase.value;
        expect(session.leave(other), RecordLeave.mayLeave);
        expect(session.phase.value, before, reason: 'not its recording');

        final answer = session.leave(owner);
        await harness.settle();
        if (answer != RecordLeave.mayLeave) {
          expect(session.phase.value.ownerKey, owner);
          expect(host.store.takes, isEmpty);
          return;
        }
        phaseAs<RecordPhase$Idle>();
        expect(host.store.takes[owner]?.duration, some);
      });

      test('an owner that cannot be asked leaves: its take is kept or thrown '
          'away', () async {
        await startLocked();
        final asks = session.leave(owner);
        if (asks != RecordLeave.mayLeave) {
          expect(session.leave(owner, mayAsk: false), RecordLeave.mayLeave);
        }
        phaseAs<RecordPhase$Idle>();
        await harness.settle();
        phaseAs<RecordPhase$Idle>();
        expect(host.sender.sent, isEmpty);
        if (asks != RecordLeave.asksToDiscard) {
          expect(host.store.takes[owner]?.duration, some);
        }
      });

      test(
        'a kept take comes back into the preview and is recorded on',
        () async {
          final take = await toPreview();
          session.setViewOnce(viewOnce: true);
          await harness.settle();
          await host.store.write(owner, take.withViewOnce(viewOnce: true));
          if (session.leave(owner) == RecordLeave.asksToDiscard) {
            return markTestSkipped('keeps no take');
          }
          session.leave(owner, mayAsk: false);
          await harness.settle();
          await session.restore(other);
          phaseAs<RecordPhase$Idle>();
          await session.restore(owner);
          expect(
            phaseAs<RecordPhase$Preview>().take,
            take.withViewOnce(viewOnce: true),
          );

          if (cannotRecordOn()) return;
          session.resume();
          await harness.settle();
          await harness.record(some);
          await harness.settle();
          final RecordPhase$RecordingLocked(:recording) = phaseAs();
          expect(recording.elapsed, some * 2);
          expect(recording.viewOnce, isTrue);
        },
      );

      test('idle takes only its own intents', () async {
        final before = session.phase.value;
        session
          ..lock()
          ..pause()
          ..resume()
          ..stopToPreview()
          ..send()
          ..cancel()
          ..trim(null)
          ..playPreview()
          ..pausePreview()
          ..seekPreview(some)
          ..setViewOnce(viewOnce: true)
          ..switchCamera()
          ..setFlash(on: true);
        await harness.settle();
        expect(session.phase.value, before);
        expect(phases, isEmpty);
        expect(cues, isEmpty);
      });

      test('says how long each kind may be, before it is recorded', () {
        for (final kind in RecordKind.values) {
          expect(
            session.longestOf(kind),
            anyOf(isNull, greaterThan(Duration.zero)),
          );
        }
      });

      group('the camera', () {
        LiveRecording live() => switch (session.phase.value) {
          RecordPhase$RecordingHeld(:final recording) ||
          RecordPhase$RecordingLocked(:final recording) ||
          RecordPhase$Paused(:final recording) => recording,
          final phase => fail('not recording: $phase'),
        };

        /// Starts, and gives the camera if it [can] do what is asked; else the
        /// test is skipped.
        Future<bool> startWith(bool Function(RecordCamera camera) can) async {
          await startHeld();
          if (live().camera case final camera? when can(camera)) return true;
          markTestSkipped('no such camera');
          return false;
        }

        test('is a round video\'s only', () async {
          await startHeld();
          if (live().kind == RecordKind.round) return;
          final before = session.phase.value;
          expect(live().camera, isNull);
          session
            ..switchCamera()
            ..setFlash(on: true)
            ..zoom(2)
            ..endZoom();
          await harness.settle();
          expect(session.phase.value, before);
        });

        test('comes nearer and goes back in the same recording', () async {
          if (!await startWith((camera) => camera.canZoom)) return;
          final before = session.phase.value;
          session
            ..zoom(1.5)
            ..zoom(3)
            ..endZoom()
            ..endZoom();
          await harness.settle();
          expect(session.phase.value, before);
          await harness.record(some);
          await harness.settle();
          expect(live().elapsed, some * 2);
        });

        test('is described while it starts, where the session knows it, and '
            'does nothing yet', () async {
          session.phase.addListener(() {
            if (session.phase.value case RecordPhase$Starting(camera: _?)) {
              session
                ..switchCamera()
                ..setFlash(on: true);
            }
          });
          await startHeld();
          final early = phases.whereType<RecordPhase$Starting>().last.camera;
          final RecordPhase$RecordingHeld(:recording) = phaseAs();
          if (recording.kind == RecordKind.voice) return expect(early, isNull);
          expect(early, harness.knowsCamera ? isNotNull : isNull);
          if (early != null) expect(recording.camera, early);
        });

        test('changes in the same recording, one change at a time', () async {
          if (!await startWith((camera) => camera.canSwitch)) return;
          session.switchCamera();
          expect(live().camera!.isSwitching, isTrue);
          final changing = session.phase.value;
          session
            ..switchCamera()
            ..setFlash(on: true);
          expect(session.phase.value, changing);
          await harness.settle();
          expect(live().camera!.isSwitching, isFalse);
          await harness.record(some);
          await harness.settle();
          expect(live().elapsed, some * 2);
        });

        test('has a light that is out after a pause', () async {
          if (!await startWith((camera) => camera.hasFlash)) return;
          session.setFlash(on: true);
          expect(live().camera!.isFlashOn, isTrue);
          session.setFlash(on: false);
          expect(live().camera!.isFlashOn, isFalse);
          session
            ..setFlash(on: true)
            ..pause();
          expect(live().camera!.isFlashOn, isFalse);
          final paused = session.phase.value;
          session
            ..setFlash(on: true)
            ..switchCamera();
          await harness.settle();
          expect(session.phase.value, paused);
          session.resume();
          await harness.settle();
          expect(live().camera!.isFlashOn, isFalse);
        });

        test('has no light on a camera without one after a change', () async {
          if (!await startWith((c) => c.canSwitch && c.hasFlash)) return;
          session
            ..setFlash(on: true)
            ..switchCamera();
          await harness.settle();
          final RecordCamera(:hasFlash, :isFlashOn) = live().camera!;
          expect(isFlashOn && !hasFlash, isFalse);
          session.setFlash(on: false);
          expect(live().camera!.isFlashOn, isFalse);
        });
      });

      group('the preview', () {
        RecordPlayback playback() => phaseAs<RecordPhase$Preview>().playback!;

        /// A take in the preview; whether it cannot be played, which skips the
        /// test.
        Future<bool> cannotPlay() async {
          await toPreview();
          if (harness.listen != null) return false;
          markTestSkipped('nothing plays it');
          return true;
        }

        Future<void> listen(int milliseconds) async {
          await harness.settle();
          await harness.listen!(Duration(milliseconds: milliseconds));
          await harness.settle();
        }

        Matcher at(int milliseconds) => isA<Duration>().having(
          (time) => time.inMilliseconds,
          'milliseconds',
          milliseconds,
        );

        test('says when nothing plays it, and ignores a play', () async {
          await toPreview();
          final before = phaseAs<RecordPhase$Preview>();
          if (harness.listen != null) {
            return expect(before.playback, const RecordPlayback());
          }
          expect(before.playback, isNull);
          session
            ..playPreview()
            ..seekPreview(some)
            ..pausePreview();
          await harness.settle();
          expect(session.phase.value, before);
        });

        test('plays, pauses in place and goes on', () async {
          if (await cannotPlay()) return;
          final told = [...cues];
          session.playPreview();
          await listen(1000);
          expect(playback().isPlaying, isTrue);
          expect(playback().position, at(1000));

          session.pausePreview();
          await listen(500);
          expect(playback().isPlaying, isFalse);
          expect(playback().position, at(1000));

          session.playPreview();
          await listen(500);
          expect(playback().position, at(1500));
          expect(cues, told, reason: 'no cue of a recording');
        });

        test('pauses at the end, and begins anew', () async {
          if (await cannotPlay()) return;
          session.playPreview();
          await listen(some.inMilliseconds + 100);
          expect(playback().isPlaying, isFalse);
          session.playPreview();
          await listen(500);
          expect(playback().isPlaying, isTrue);
          expect(playback().position, at(500));
        });

        test('is sought inside the take', () async {
          if (await cannotPlay()) return;
          session.seekPreview(const Duration(seconds: 2));
          await harness.settle();
          expect(
            playback(),
            const RecordPlayback(position: Duration(seconds: 2)),
          );
          session.playPreview();
          await listen(500);
          expect(playback().position, at(2500));
          session
            ..pausePreview()
            ..seekPreview(const Duration(minutes: 1));
          await harness.settle();
          expect(playback().position, some);
          session.seekPreview(const Duration(seconds: -1));
          await harness.settle();
          expect(playback().position, Duration.zero);
        });

        for (final played in [true, false]) {
          test('a finger that seeks holds it, and it '
              '${played ? 'goes on' : 'stays paused'} after', () async {
            if (await cannotPlay()) return;
            if (played) session.playPreview();
            await listen(100);
            session
              ..seekPreview(const Duration(seconds: 2), settled: false)
              ..seekPreview(const Duration(seconds: 1), settled: false);
            await listen(500);
            expect(playback().isPlaying, isFalse);
            expect(playback().position, at(1000));
            session.seekPreview(const Duration(milliseconds: 1500));
            await listen(500);
            expect(playback().isPlaying, played);
            expect(playback().position, at(played ? 2000 : 1500));
          });
        }

        test('plays only the kept part', () async {
          if (await cannotPlay() || cannotTrim()) return;
          session
            ..trim(const RecordTrim(Duration(seconds: 1), Duration(seconds: 2)))
            ..pausePreview();
          await harness.settle();
          session.seekPreview(Duration.zero);
          await harness.settle();
          expect(playback().position, at(1000));
          session.playPreview();
          await listen(500);
          expect(playback().position, at(1500));
          await listen(1000);
          expect(playback().isPlaying, isFalse);
          expect(
            playback().position.inMilliseconds,
            inInclusiveRange(1000, 2000),
          );
        });

        test('stands still while a handle is held', () async {
          if (await cannotPlay() || cannotTrim()) return;
          session.playPreview();
          await listen(100);
          const range = RecordTrim(Duration(seconds: 1), Duration(seconds: 3));
          session.trim(range, settled: false);
          await listen(500);
          expect(phaseAs<RecordPhase$Preview>().take.trim, range);
          expect(playback().isPlaying, isFalse);
          expect(playback().position, at(1000));
        });

        test('a refused play leaves it paused with the reason, until the next '
            'play', () async {
          if (await cannotPlay()) return;
          final before = phaseAs<RecordPhase$Preview>();
          harness.refuseNextPlay!();
          session.playPreview();
          await harness.settle();
          expect(playback().isPlaying, isFalse);
          expect(playback().refusal, isNotNull);
          expect(phaseAs<RecordPhase$Preview>().take, before.take);
          expect(phases.whereType<RecordPhase$Refused>(), isEmpty);
          session
            ..seekPreview(const Duration(seconds: 1))
            ..pausePreview();
          await harness.settle();
          expect(playback().refusal, isNotNull);

          session.playPreview();
          await listen(100);
          expect(playback().isPlaying, isTrue);
          expect(playback().refusal, isNull);
        });

        test('one the host did not take is there again, paused', () async {
          if (await cannotPlay()) return;
          session.playPreview();
          await listen(1000);
          host.sender.takesEverything = false;
          session.send();
          await harness.settle();
          expect(playback().isPlaying, isFalse);
        });

        test('a cut the rules do not allow is not taken as it is', () async {
          final take = await toPreview();
          final rules = phaseAs<RecordPhase$Preview>().trimRules;
          const range = RecordTrim(Duration(seconds: 1), Duration(seconds: 1));
          session.trim(range);
          await harness.settle();
          final cut = phaseAs<RecordPhase$Preview>().take.trim;
          if (rules == null) return expect(cut, isNull);
          expect(rules.offersFor(take.duration), isTrue);
          expect(cut, rules.fit(range, take.duration));
        });
      });

      test('is silent once disposed', () async {
        await startLocked();
        await session.dispose();
        await session.dispose();
        phases.clear();
        cues.clear();
        session
          ..send()
          ..cancel();
        expect(session.start(owner), isFalse);
        await harness.settle();
        expect(phases, isEmpty);
        expect(cues, isEmpty);
        expect(host.sender.sent, isEmpty);
      });
    });
  }
}

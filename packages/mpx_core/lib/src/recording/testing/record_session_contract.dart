import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/recording/record_phase.dart';
import 'package:mpx_core/src/recording/record_seams.dart';
import 'package:mpx_core/src/recording/record_session.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';
import 'package:mpx_core/src/recording/testing/fake_record_sender.dart';
import 'package:mpx_core/src/recording/testing/fake_record_take_store.dart';

/// The host's side of a [RecordSession] contract run: hand it to the session
/// under test.
final class RecordSessionHost {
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
    this.shortest,
    this.settle = pumpEventQueue,
    this.dispose,
  });

  /// The session under test, in idle.
  final RecordSession session;

  /// Lets this much be recorded while the session records.
  final FutureOr<void> Function(Duration time) record;

  /// Makes the recorder fail the next start or resume.
  final void Function() refuseNext;

  /// The shortest recording the session keeps; null when it keeps any.
  final Duration? shortest;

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

          expect(phases, [
            isA<RecordPhase$Starting>(),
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
        session.trim(range);
        await harness.settle();
        expect(phaseAs<RecordPhase$Preview>().take.trim, range);
        session.trim(null);
        await harness.settle();
        expect(phaseAs<RecordPhase$Preview>().take.trim, isNull);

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
          ..setViewOnce(viewOnce: true);
        await harness.settle();
        expect(session.phase.value, before);
        expect(phases, isEmpty);
        expect(cues, isEmpty);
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

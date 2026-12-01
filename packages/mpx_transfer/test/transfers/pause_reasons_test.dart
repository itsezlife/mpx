import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:fake_async/fake_async.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_transfer/mpx_transfer.dart';
import 'package:mpx_transfer/testing.dart';

import '../support.dart';

void main() {
  group('user', () {
    test('entered by pause, left by resume', () async {
      final h = await harness();
      final id = h.addUpload(total: 10);
      h.runner.progress(id, 4, total: 10);

      h.transfers.pause(id);
      expect(
        await stateOf(h.transfers, id),
        const TransferState.paused(
          reason: PauseReason.user,
          done: 4,
          total: 10,
        ),
      );

      h.transfers.resume(id);
      expect(
        await stateOf(h.transfers, id),
        const TransferState.queued(total: 10),
      );
    });

    test('stays across connectivity and the foreground', () async {
      final lifecycle = ManualPlaybackLifecycleSource(
        initial: AppLifecycleState.paused,
      );
      final h = await harness(lifecycle: lifecycle);
      final id = h.addUpload();
      h.transfers.pause(id);

      h.transfers
        ..connectivityChanged(online: false)
        ..connectivityChanged(online: true);
      lifecycle.emit(AppLifecycleState.resumed);

      expect(
        await stateOf(h.transfers, id),
        const TransferState.paused(reason: PauseReason.user),
      );
    });
  });

  group('systemInterrupted', () {
    late ManualPlaybackLifecycleSource lifecycle;
    late FakeTransferEnvelope envelope;
    late TransfersHarness h;

    setUp(() async {
      lifecycle = ManualPlaybackLifecycleSource(
        initial: AppLifecycleState.resumed,
      );
      envelope = FakeTransferEnvelope();
      addTearDown(envelope.close);
      h = await harness(lifecycle: lifecycle, envelope: envelope);
    });

    test('entered when the system ends the envelope', () async {
      final id = h.addUpload(total: 10);
      h.runner.progress(id, 3, total: 10);
      lifecycle.emit(AppLifecycleState.hidden);

      envelope.emit(const TransferEnvelopeEvent.systemEnded());

      expect(
        await stateOf(h.transfers, id),
        const TransferState.paused(
          reason: PauseReason.systemInterrupted,
          done: 3,
          total: 10,
        ),
      );
      expect(h.runner.isRunning(id), isFalse);
    });

    test('left when the app is in the foreground again', () async {
      final id = h.addUpload(total: 10);
      lifecycle.emit(AppLifecycleState.hidden);
      envelope.emit(const TransferEnvelopeEvent.systemEnded());

      lifecycle.emit(AppLifecycleState.inactive);
      expect(
        await stateOf(h.transfers, id),
        isA<TransferState$Paused>(),
        reason: 'visible but not focused is not the foreground',
      );

      lifecycle.emit(AppLifecycleState.resumed);
      expect(
        await stateOf(h.transfers, id),
        const TransferState.queued(total: 10),
      );
      expect(h.runner.isRunning(id), isTrue);
    });

    test('touches no in-process job', () async {
      final system = h.addUpload();
      final local = h.addUpload(durability: TransferDurability.inProcess);
      envelope.emit(const TransferEnvelopeEvent.systemEnded());

      expect(await stateOf(h.transfers, system), isA<TransferState$Paused>());
      expect(await stateOf(h.transfers, local), const TransferState.queued());
    });

    test('left at a start in the foreground', () async {
      final id = h.addUpload();
      lifecycle.emit(AppLifecycleState.hidden);
      envelope.emit(const TransferEnvelopeEvent.systemEnded());
      // The process ends in the background; the next one starts in front.
      await h.transfers.dispose();
      lifecycle.emit(AppLifecycleState.resumed);

      expect(
        await stateOf(await h.restart(), id),
        const TransferState.queued(),
      );
    });

    test('kept at a start in the background', () async {
      final id = h.addUpload();
      lifecycle.emit(AppLifecycleState.hidden);
      envelope.emit(const TransferEnvelopeEvent.systemEnded());

      expect(
        await stateOf(await h.restart(), id),
        const TransferState.paused(reason: PauseReason.systemInterrupted),
      );
    });
  });

  group('awaitingNetwork', () {
    test('entered by a network failure while offline', () async {
      final h = await harness();
      final id = h.addUpload(total: 10);
      h.runner.progress(id, 5, total: 10);
      h.transfers.connectivityChanged(online: false);
      expect(
        await stateOf(h.transfers, id),
        const TransferState.running(done: 5, total: 10),
        reason: 'going offline stops nothing by itself',
      );

      h.runner.fail(id, TransferFailureKind.network);

      expect(
        await stateOf(h.transfers, id),
        const TransferState.paused(
          reason: PauseReason.awaitingNetwork,
          done: 5,
          total: 10,
        ),
      );
    });

    test('not entered by another failure while offline', () async {
      final h = await harness(online: false);
      final id = h.addUpload();
      h.runner.fail(id, TransferFailureKind.server, retryable: false);
      expect(await stateOf(h.transfers, id), isA<TransferState$Failed>());
    });

    test('left when connectivity comes back', () async {
      final h = await harness(online: false);
      final id = h.addUpload(total: 10);
      h.runner.fail(id, TransferFailureKind.network);

      h.transfers.connectivityChanged(online: true);

      expect(
        await stateOf(h.transfers, id),
        const TransferState.queued(total: 10),
      );
      expect(h.runner.isRunning(id), isTrue);
    });
  });

  group('awaitingNetwork at a start', () {
    test('left at a start while online, kept at one while offline', () async {
      final h = await harness(online: false);
      final id = h.addUpload(total: 10);
      h.runner.fail(id, TransferFailureKind.network);

      final offline = await h.restart(online: false);
      expect(
        await stateOf(offline, id),
        const TransferState.paused(
          reason: PauseReason.awaitingNetwork,
          done: 0,
          total: 10,
        ),
      );

      final online = await h.restart();
      expect(await stateOf(online, id), const TransferState.queued(total: 10));
      expect(h.runner.isRunning(id), isTrue);
    });

    test(
      "entered by an upload's transient server failure while offline",
      () async {
        final h = await harness(online: false);
        final id = h.addUpload();
        h.runner.fail(id, TransferFailureKind.server);
        expect(
          await stateOf(h.transfers, id),
          isA<TransferState$Paused>().having(
            (s) => s.reason,
            'reason',
            PauseReason.awaitingNetwork,
          ),
        );
      },
    );
  });

  group('awaitingRetry', () {
    /// An upload whose transient failures, one per run, the test makes.
    void failing(void Function(FakeAsync async, TransfersHarness h) body) =>
        fakeAsync((async) {
          final h = harnessIn(
            async,
            now: () => DateTime.utc(2026).add(async.elapsed),
          );
          body(async, h);
          unawaited(h.transfers.dispose());
          async.flushMicrotasks();
        });

    for (final kind in [
      TransferFailureKind.network,
      TransferFailureKind.server,
    ]) {
      test('entered by an upload\'s transient ${kind.name} failure while '
          'online, left when its delay ends', () {
        failing((async, h) {
          final id = h.addUpload(total: 10);
          h.runner.fail(id, kind);
          expect(
            h.transfers.debugSnapshot().jobs.single.state,
            const TransferState.paused(
              reason: PauseReason.awaitingRetry,
              done: 0,
              total: 10,
            ),
          );
          async.elapse(const Duration(milliseconds: 999));
          expect(h.runner.isRunning(id), isFalse);
          async.elapse(const Duration(milliseconds: 1));
          expect(h.runner.isRunning(id), isTrue);
        });
      });
    }

    test('the delay doubles with each failure in a row, at most 60 s', () {
      failing((async, h) {
        final id = h.addUpload();
        final waits = <int>[];
        for (var i = 0; i < 9; i++) {
          h.runner.fail(id, TransferFailureKind.network);
          var seconds = 0;
          while (!h.runner.isRunning(id)) {
            async.elapse(const Duration(seconds: 1));
            seconds++;
          }
          waits.add(seconds);
        }
        expect(waits, [1, 2, 4, 8, 16, 32, 60, 60, 60]);
      });
    });

    test('a completion starts the count again', () {
      failing((async, h) {
        final id = h.addUpload();
        h.runner.fail(id, TransferFailureKind.network);
        async.elapse(const Duration(seconds: 1));
        h.runner.complete(id, const FakeTransferResult('ref'));
        final next = h.addUpload();
        h.runner.fail(next, TransferFailureKind.network);
        async.elapse(const Duration(seconds: 1));
        expect(h.runner.isRunning(next), isTrue);
      });
    });

    test('not entered by a failure that cannot pass, nor by a download', () {
      failing((async, h) {
        final refused = h.addUpload();
        h.runner.fail(refused, TransferFailureKind.server, retryable: false);
        final local = h.addUpload();
        h.runner.fail(local, TransferFailureKind.local);
        final download = h.addDownload(photo);
        h.runner.fail(download, TransferFailureKind.network);
        for (final job in h.transfers.debugSnapshot().jobs) {
          expect(job.state, isA<TransferState$Failed>());
        }
      });
    });

    test('left by resume, by connectivity coming back, at a start', () async {
      final h = await harness();
      final byResume = h.addUpload();
      h.runner.fail(byResume, TransferFailureKind.network);
      expect(h.transfers.resume(byResume), isTrue);
      expect(h.runner.isRunning(byResume), isTrue);

      final byNetwork = h.addUpload();
      h.runner.fail(byNetwork, TransferFailureKind.network);
      h.transfers
        ..connectivityChanged(online: false)
        ..connectivityChanged(online: true);
      expect(h.runner.isRunning(byNetwork), isTrue);

      final atStart = h.addUpload();
      h.runner.fail(atStart, TransferFailureKind.network);
      await h.restart();
      expect(h.runner.isRunning(atStart), isTrue);
    });

    test('a cancel ends the wait', () {
      failing((async, h) {
        final id = h.addUpload();
        h.runner.fail(id, TransferFailureKind.network);
        expect(h.transfers.cancel(id), isTrue);
        async.elapse(const Duration(minutes: 1));
        expect(h.runner.isRunning(id), isFalse);
        expect(
          async.pendingTimers.where((t) => t.duration.inSeconds == 1),
          isEmpty,
        );
      });
    });
  });

  group('awaitingResume', () {
    test(
      'entered at start by a download that does not resume by itself',
      () async {
        final h = await harness();
        final auto = h.addDownload(photo, total: 10, resumeOnStart: false);
        final user = h.addDownload(video);
        h.runner.progress(auto, 6, total: 10);

        final restarted = await h.restart();

        expect(
          await stateOf(restarted, auto),
          const TransferState.paused(
            reason: PauseReason.awaitingResume,
            done: 6,
            total: 10,
          ),
        );
        expect(await stateOf(restarted, user), const TransferState.queued());
        expect(h.runner.isRunning(auto), isFalse);
        expect(h.runner.isRunning(user), isTrue);
      },
    );

    test('not entered by an upload, which always resumes', () async {
      final h = await harness();
      final id = h.addUpload();
      expect(
        await stateOf(await h.restart(), id),
        const TransferState.queued(),
      );
    });

    test('left by resume', () async {
      final h = await harness();
      final id = h.addDownload(photo, resumeOnStart: false);
      final restarted = await h.restart();

      expect(restarted.resume(id), isTrue);

      expect(await stateOf(restarted, id), const TransferState.queued());
      expect(h.runner.isRunning(id), isTrue);
    });
  });
}

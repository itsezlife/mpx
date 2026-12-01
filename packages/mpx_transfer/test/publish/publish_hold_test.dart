import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show AppLifecycleState;

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_transfer/mpx_transfer.dart';
import 'package:mpx_transfer/testing.dart';

import '../upload/upload_support.dart';
import 'publish_support.dart';

/// A publish that fails on the network is held, never failed; only a
/// rejection fails it.
///
/// | Publisher's answer | Offline | Online |
/// | --- | --- | --- |
/// | `unreachable` | `paused(awaitingNetwork)`; publishes again when connectivity comes back | `paused(awaitingRetry)`; publishes again after the backoff (1 s doubling, at most 60 s, no limit) |
/// | `unreachable(retryAfter)` | as above | `paused(awaitingRetry)` for `retryAfter` |
/// | a throw | `paused(awaitingNetwork)`, as unreachable | `failed(publish, publisherError, retryable)` |
/// | `rejected(retryable)` | `failed(publish, reason, retryable)` | the same |
///
/// Every later call carries the job's idempotency key; coming online ends
/// any hold at once; a hold does not outlive the run.
void main() {
  late RecordingDiagnostics recorder;
  setUp(() => recorder = RecordingDiagnostics.install());

  /// What a job reads right after its first publish call, per row.
  final table =
      <
        ({
          String answer,
          bool online,
          void Function(FakePublisher publisher) script,
          PublishJobState state,
        })
      >[
        (
          answer: 'unreachable',
          online: false,
          script: (p) => p.answerWith(const PublishOutcome.unreachable()),
          state: const PublishJobState.paused(PauseReason.awaitingNetwork),
        ),
        (
          answer: 'unreachable',
          online: true,
          script: (p) => p.answerWith(const PublishOutcome.unreachable()),
          state: const PublishJobState.paused(PauseReason.awaitingRetry),
        ),
        (
          answer: 'unreachable(retryAfter)',
          online: true,
          script: (p) => p.answerWith(
            const PublishOutcome.unreachable(retryAfter: Duration(seconds: 5)),
          ),
          state: const PublishJobState.paused(PauseReason.awaitingRetry),
        ),
        (
          answer: 'a throw',
          online: false,
          script: (p) => p.throwOnNext(StateError('down')),
          state: const PublishJobState.paused(PauseReason.awaitingNetwork),
        ),
        (
          answer: 'a throw',
          online: true,
          script: (p) => p.throwOnNext(StateError('down')),
          state: const PublishJobState.failed(
            stage: PublishStage.publish,
            reason: PublishFailureReason.publisherError,
            retryable: true,
          ),
        ),
        for (final online in [false, true])
          for (final retryable in [false, true])
            (
              answer: 'rejected(retryable: $retryable)',
              online: online,
              script: (p) => p.answerWith(
                PublishOutcome.rejected(reason: 'no', retryable: retryable),
              ),
              state: PublishJobState.failed(
                stage: PublishStage.publish,
                reason: const PublishFailureReason('no'),
                retryable: retryable,
              ),
            ),
      ];

  for (final row in table) {
    test('${row.answer} while ${row.online ? 'online' : 'offline'} reads '
        '${row.state}', () async {
      final h = await publishing([fakeTransport()], online: row.online);
      final publisher = FakePublisher();
      row.script(publisher);
      h.transfers.registerPublisher(publisherId, publisher);

      final job = h.transfers.publish(requestOf(const []));
      await pumpEventQueue();

      expect(job.snapshot.state, row.state);
      expect(publisher.calls, hasLength(1));
    });
  }

  /// Runs [body] in a fake-async zone over a publishing harness opened
  /// there, with a clock that reads the zone's time, and disposes it in the
  /// zone: its journal's writes are the zone's to finish.
  void held(
    void Function(FakeAsync async, UploadsHarness h) body, {
    bool online = true,
    List<UploadTransport>? transports,
  }) => fakeAsync((async) {
    UploadsHarness? opened;
    unawaited(
      UploadsHarness.open(
        lifecycle: ManualPlaybackLifecycleSource(
          initial: AppLifecycleState.resumed,
        ),
        transports: transports ?? [fakeTransport()],
        now: () => DateTime.utc(2026).add(async.elapsed),
        wait: (_) async {},
        files: sourceFiles,
        online: online,
      ).then((built) => opened = built),
    );
    async.flushMicrotasks();
    final h = opened!;
    body(async, h);
    unawaited(h.transfers.dispose());
    async.flushMicrotasks();
  });

  test('offline: held until connectivity comes back, then published once '
      'with the same key', () {
    held((async, h) {
      final publisher = FakePublisher()..throwOnNext(StateError('down'));
      h.transfers.registerPublisher(publisherId, publisher);
      final job = h.transfers.publish(requestOf(const []));
      async.flushMicrotasks();
      expect(
        job.snapshot.state,
        const PublishJobState.paused(PauseReason.awaitingNetwork),
      );

      async.elapse(const Duration(minutes: 10));
      expect(publisher.calls, hasLength(1), reason: 'no timer offline');

      h.transfers.connectivityChanged(online: true);
      async.flushMicrotasks();

      expect(job.snapshot.state, isA<PublishJobState$Completed>());
      expect(publisher.calls, hasLength(2));
      expect(
        publisher.calls.map((call) => call.idempotencyKey).toSet(),
        hasLength(1),
      );
    }, online: false);
  });

  test('online: each unreachable waits 1 s doubling up to 60 s, with no '
      'limit, then publishes with the same key', () {
    held((async, h) {
      final publisher = FakePublisher();
      for (var i = 0; i < 9; i++) {
        publisher.answerWith(const PublishOutcome.unreachable());
      }
      h.transfers.registerPublisher(publisherId, publisher);
      final job = h.transfers.publish(requestOf(const []));
      async.flushMicrotasks();

      final waits = <int>[];
      var elapsed = 0;
      while (publisher.calls.length < 10) {
        final before = publisher.calls.length;
        async.elapse(const Duration(seconds: 1));
        elapsed++;
        if (publisher.calls.length > before) {
          waits.add(elapsed);
          elapsed = 0;
        }
      }

      expect(waits, [1, 2, 4, 8, 16, 32, 60, 60, 60]);
      expect(job.snapshot.state, isA<PublishJobState$Completed>());
      expect(
        publisher.calls.map((call) => call.idempotencyKey).toSet(),
        hasLength(1),
      );
    }, online: true);
  });

  test("a rate limit's retryAfter replaces the backoff's delay", () {
    held((async, h) {
      final publisher = FakePublisher()
        ..answerWith(
          const PublishOutcome.unreachable(retryAfter: Duration(seconds: 5)),
        );
      h.transfers.registerPublisher(publisherId, publisher);
      h.transfers.publish(requestOf(const []));
      async
        ..flushMicrotasks()
        ..elapse(const Duration(milliseconds: 4999));
      expect(publisher.calls, hasLength(1));
      async.elapse(const Duration(milliseconds: 1));
      expect(publisher.calls, hasLength(2));
    }, online: true);
  });

  test('coming online ends a backoff at once', () {
    held((async, h) {
      final publisher = FakePublisher()
        ..answerWith(const PublishOutcome.unreachable(retryAfter: _long));
      h.transfers
        ..registerPublisher(publisherId, publisher)
        ..publish(requestOf(const []))
        ..connectivityChanged(online: false);
      async.flushMicrotasks();
      expect(publisher.calls, hasLength(1));

      h.transfers.connectivityChanged(online: true);
      async.flushMicrotasks();

      expect(publisher.calls, hasLength(2));
    }, online: true);
  });

  test('a cancel during a hold ends it: the publisher is not called '
      'again', () {
    held((async, h) {
      final publisher = FakePublisher()
        ..answerWith(const PublishOutcome.unreachable());
      h.transfers.registerPublisher(publisherId, publisher);
      final job = h.transfers.publish(requestOf(const []));
      async.flushMicrotasks();

      expect(job.cancel(), isTrue);
      async.elapse(const Duration(minutes: 5));

      expect(publisher.calls, hasLength(1));
    }, online: true);
  });

  test('three jobs of one ordering group made offline publish 1, 2, 3, '
      'once each, when connectivity comes back', () async {
    final h = await publishing([fakeTransport()], online: false);
    var reachable = false;
    final published = <List<int>>[];
    h.transfers.registerPublisher(
      publisherId,
      _Remote(() => reachable, published),
    );
    for (var n = 1; n <= 3; n++) {
      h.transfers.publish(
        requestOf(const [], orderingGroup: 'chat', payload: [n]),
      );
    }
    await pumpEventQueue();
    expect(published, isEmpty);

    reachable = true;
    h.transfers.connectivityChanged(online: true);
    await pumpEventQueue();

    expect(published, [
      [1],
      [2],
      [3],
    ]);
  });

  test('a hold does not outlive the run: a restart publishes again, held '
      'again while still offline, published once online', () async {
    final h = await publishing([fakeTransport()], online: false);
    final publisher = FakePublisher()
      ..answerWith(const PublishOutcome.unreachable());
    h.transfers.registerPublisher(publisherId, publisher);
    final id = h.transfers.publish(requestOf(const [])).id;
    await pumpEventQueue();

    final offline = await h.restart(online: false);
    publisher.answerWith(const PublishOutcome.unreachable());
    offline.registerPublisher(publisherId, publisher);
    await pumpEventQueue();
    expect(
      offline.publishJob(id)!.snapshot.state,
      const PublishJobState.paused(PauseReason.awaitingNetwork),
    );

    final online = await h.restart();
    online.registerPublisher(publisherId, publisher);
    await pumpEventQueue();

    expect(
      online.publishJob(id)!.snapshot.state,
      isA<PublishJobState$Completed>(),
    );
    expect(publisher.calls, hasLength(3));
    expect(
      publisher.calls.map((call) => call.idempotencyKey).toSet(),
      hasLength(1),
    );
  });

  test('an upload that fails transiently online is held for its backoff, '
      'then runs again and the job publishes', () {
    held((async, h) {
      final publisher = FakePublisher();
      h.transfers.registerPublisher(publisherId, publisher);
      final job = h.transfers.publish(
        requestOf([itemOf('a', PublishSource.prepared(preparedOf(10)))]),
      );
      async.flushMicrotasks();
      expect(
        job.snapshot.state,
        const PublishJobState.paused(PauseReason.awaitingRetry),
      );

      async.elapse(const Duration(seconds: 1));

      expect(job.snapshot.state, isA<PublishJobState$Completed>());
      expect(publisher.calls, hasLength(1));
    }, transports: [fakeTransport(partSize: 10)..failPart(0, times: 5)]);
  });

  test('the hold is reported on the outcome event, without the error', () {
    held((async, h) {
      h.transfers.registerPublisher(
        publisherId,
        FakePublisher()..answerWith(const PublishOutcome.unreachable()),
      );
      h.transfers.publish(requestOf(const []));
      async.flushMicrotasks();

      expect(
        recorder.whereOp(PublishOp.outcome).last,
        isMpxEvent(
          level: MpxEventLevel.warning,
          fields: {
            'outcome': 'unreachable',
            'retryable': true,
            'serverKeys': 0,
            'hold': 'awaitingRetry',
            'failures': 1,
            'delayMs': 1000,
          },
        ),
      );
    });
  });
}

const Duration _long = Duration(hours: 1);

/// A remote end that is reachable only when [reachable] says so, and keeps
/// each payload it published once per key.
final class _Remote implements Publisher {
  _Remote(this.reachable, this.published);

  final bool Function() reachable;
  final List<List<int>> published;
  final Set<String> _keys = {};

  @override
  Future<PublishOutcome> publish(
    Uint8List payload,
    Map<String, PublishItemRefs> items,
    String idempotencyKey,
  ) async {
    if (!reachable()) return const PublishOutcome.unreachable();
    if (_keys.add(idempotencyKey)) published.add([...payload]);
    return PublishOutcome.published();
  }
}

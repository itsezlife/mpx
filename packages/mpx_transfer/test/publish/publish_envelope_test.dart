import 'dart:typed_data';
import 'dart:ui' show AppLifecycleState;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_transfer/mpx_transfer.dart';
import 'package:mpx_transfer/testing.dart';

import '../upload/upload_support.dart';
import 'publish_support.dart';

void main() {
  late ManualPlaybackLifecycleSource lifecycle;
  late FakeTransferEnvelope envelope;
  late UploadsHarness h;
  late FakePublisher publisher;
  late FakeUploadTransport transport;

  Future<void> open({
    TransferEnvelopeStartRule rule = TransferEnvelopeStartRule.always,
  }) async {
    lifecycle = ManualPlaybackLifecycleSource(
      initial: AppLifecycleState.resumed,
    );
    envelope = FakeTransferEnvelope(startRule: rule);
    addTearDown(envelope.close);
    h = await publishing(
      [transport = fakeTransport(holdParts: true)],
      lifecycle: lifecycle,
      envelope: envelope,
      envelopeConfig: FakeTransferEnvelope.config,
    );
    h.transfers.registerPublisher(publisherId, publisher = FakePublisher());
  }

  /// A text: a job with no items, through [publisherId].
  PublishRequest text({
    TransferDurability durability = TransferDurability.system,
    bool hold = false,
  }) => PublishRequest(
    items: const [],
    payload: Uint8List.fromList(const [1]),
    publisher: publisherId,
    durability: durability,
    hold: hold,
  );

  Future<List<PublishJobSnapshot>> jobs() => h.transfers.watchJobs().first;

  test(
    'a publish job uploads system by default, inside the envelope',
    () async {
      await open();
      h.transfers.publish(
        requestOf([itemOf('a', PublishSource.prepared(preparedOf(10)))]),
      );
      await pumpEventQueue();
      final upload = (await h.transfers.watch().first).single;
      expect(upload.durability, TransferDurability.system);
      expect(envelope.current!.jobs, {upload.id});
    },
  );

  test(
    'long rule: a video starts the envelope, a small photo does not',
    () async {
      await open(rule: TransferEnvelopeStartRule.long);
      h.transfers.publish(
        requestOf([itemOf('p', PublishSource.prepared(preparedOf(10)))]),
      );
      await pumpEventQueue();
      expect(envelope.starts, isEmpty);
      h.transfers.publish(
        requestOf([
          itemOf(
            'v',
            PublishSource.prepared(preparedOf(10, kind: PreparedKind.video)),
          ),
        ]),
      );
      await pumpEventQueue();
      expect(envelope.starts, hasLength(1));
      expect(envelope.current!.jobs, hasLength(2), reason: 'the photo joins');
    },
  );

  test('ended by the system, the owner sees the job paused and it resumes '
      'in the foreground', () async {
    await open();
    final job = h.transfers.publish(
      requestOf([itemOf('a', PublishSource.prepared(preparedOf(10)))]),
    );
    await pumpEventQueue();
    lifecycle.emit(AppLifecycleState.hidden);
    envelope.emit(const TransferEnvelopeEvent.systemEnded());
    await pumpEventQueue();
    expect(
      (await jobs()).single.state,
      const PublishJobState.paused(PauseReason.systemInterrupted),
    );
    lifecycle.emit(AppLifecycleState.resumed);
    await pumpEventQueue();
    expect(job.snapshot.state, const PublishJobState.uploading());
  });

  test('cancel all removes the publish jobs in the envelope', () async {
    await open();
    final job = h.transfers.publish(
      requestOf([
        itemOf('a', PublishSource.prepared(preparedOf(10))),
        itemOf('b', PublishSource.prepared(preparedOf(10))),
      ], tag: 'chat:1:m'),
    );
    await pumpEventQueue();
    final lists = <List<PublishJobId>>[];
    h.transfers.watchJobs().listen(
      (jobs) => lists.add([for (final job in jobs) job.id]),
    );
    var ended = false;
    job.watch().listen((_) {}, onDone: () => ended = true);
    await pumpEventQueue();
    expect(lists.last, [job.id]);

    envelope.emit(const TransferEnvelopeEvent.userCancelledAll());
    await pumpEventQueue();

    expect(lists.last, isEmpty);
    expect(ended, isTrue);
    expect(h.transfers.publishJob(job.id), isNull);
    expect(await h.transfers.watch().first, isEmpty);

    await h.settle();
    await h.kill();
    expect(h.transfers.publishJob(job.id), isNull, reason: 'gone after a kill');
  });

  group('publish work', () {
    test('a publish under way with nothing to upload holds the envelope '
        'where it starts for every job; it ends with the answer', () async {
      await open();
      publisher.hold = true;
      h.transfers.publish(text());
      await pumpEventQueue();
      expect(envelope.starts, [
        const TransferEnvelopeProgress(jobs: {}, done: 0, total: 0),
      ]);
      expect(envelope.isStarted, isTrue);

      publisher.answer();
      await pumpEventQueue();
      expect(envelope.stops, 1);
      expect(envelope.isStarted, isFalse);
    });

    test('a publish held for the network holds it too', () async {
      await open();
      h.transfers.connectivityChanged(online: false);
      publisher.answerWith(const PublishOutcome.unreachable());
      final job = h.transfers.publish(text());
      await pumpEventQueue();
      expect(
        job.snapshot.state,
        const PublishJobState.paused(PauseReason.awaitingNetwork),
      );
      expect(envelope.isStarted, isTrue);

      h.transfers.connectivityChanged(online: true);
      await pumpEventQueue();
      expect(job.snapshot.state, isA<PublishJobState$Completed>());
      expect(envelope.isStarted, isFalse);
    });

    test('where only a long job starts it, a text starts none', () async {
      await open(rule: TransferEnvelopeStartRule.long);
      publisher.hold = true;
      h.transfers.publish(text());
      await pumpEventQueue();
      expect(envelope.starts, isEmpty);
    });

    test('an envelope a long upload started stays until its publish '
        'answers', () async {
      await open(rule: TransferEnvelopeStartRule.long);
      publisher.hold = true;
      h.transfers.publish(
        requestOf([
          itemOf(
            'v',
            PublishSource.prepared(preparedOf(10, kind: PreparedKind.video)),
          ),
        ]),
      );
      await pumpEventQueue();
      expect(envelope.starts, hasLength(1));
      transport.ack(0);
      await pumpEventQueue();
      expect(
        (await h.transfers.watch().first).single.state,
        isA<TransferState$Completed>(),
      );
      expect(publisher.pending, hasLength(1));
      expect(envelope.stops, 0, reason: 'the publish is under way');
      expect(envelope.isStarted, isTrue);

      publisher.answer();
      await pumpEventQueue();
      expect(envelope.stops, 1);
    });

    test('no envelope for an in-process publish, a held one, or one waiting '
        'for its publisher', () async {
      await open();
      publisher.hold = true;
      h.transfers
        ..publish(text(durability: TransferDurability.inProcess))
        ..publish(text(hold: true))
        ..publish(
          PublishRequest(
            items: const [],
            payload: Uint8List.fromList(const [1]),
            publisher: 'not.registered',
          ),
        );
      await pumpEventQueue();
      expect(envelope.starts, isEmpty);
    });

    test('ended by the system, it starts again only back in the '
        'foreground', () async {
      await open();
      publisher.hold = true;
      h.transfers.publish(text());
      await pumpEventQueue();
      lifecycle.emit(AppLifecycleState.hidden);
      envelope.emit(const TransferEnvelopeEvent.systemEnded());
      await pumpEventQueue();
      expect(envelope.isStarted, isFalse);
      h.transfers.publish(text());
      await pumpEventQueue();
      expect(envelope.starts, hasLength(1), reason: 'not in the background');

      lifecycle.emit(AppLifecycleState.resumed);
      await pumpEventQueue();
      expect(envelope.starts, hasLength(2));
    });

    test('refused, it is not asked again until the work drains', () async {
      await open();
      envelope.refusal = 'notVisible';
      publisher.hold = true;
      h.transfers.publish(text());
      await pumpEventQueue();
      h.transfers.publish(text());
      await pumpEventQueue();
      expect(envelope.starts, hasLength(1));

      publisher
        ..answer()
        ..answer();
      await pumpEventQueue();
      envelope.refusal = null;
      h.transfers.publish(text());
      await pumpEventQueue();
      expect(envelope.starts, hasLength(2));
    });

    test('cancel all leaves a text going, and starts no envelope for it '
        'until the foreground', () async {
      await open();
      publisher.hold = true;
      h.transfers.publish(
        requestOf([itemOf('a', PublishSource.prepared(preparedOf(10)))]),
      );
      final sending = h.transfers.publish(text());
      await pumpEventQueue();
      expect(envelope.starts, hasLength(1));

      envelope.emit(const TransferEnvelopeEvent.userCancelledAll());
      await pumpEventQueue();
      expect(h.transfers.publishJob(sending.id), isNotNull);
      expect(envelope.starts, hasLength(1));

      lifecycle
        ..emit(AppLifecycleState.hidden)
        ..emit(AppLifecycleState.resumed);
      await pumpEventQueue();
      expect(envelope.starts, hasLength(2));
    });
  });
}

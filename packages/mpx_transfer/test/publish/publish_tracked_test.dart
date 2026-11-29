import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart' show BytesCacheKey;
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_transfer/mpx_transfer.dart';

import '../support.dart' show photo;
import '../upload/upload_support.dart';
import 'publish_support.dart';
import 'tracked_support.dart';

void main() {
  TrackedTransfersContract.run(() async {
    final h = await TrackedHarness.open();
    final source = keyOf('contract');
    return TrackedTransfersHarness(
      transfers: h.tracked,
      content: photo,
      advance: h.step,
      interrupt: (key) async {
        if (key == source) {
          h.transfers.debugSimulateSystemInterruption();
        } else {
          h.transfers.connectivityChanged(online: false);
          h.fetcher
            ..online = false
            ..failAll();
        }
        await pumpEventQueue();
      },
      resumeInterrupted: (key) async {
        h.fetcher.online = true;
        h.transfers.connectivityChanged(online: true);
        await pumpEventQueue();
      },
      uploadSource: source,
      startUpload: () => h.publish(['contract']),
      publish: h.answer,
    );
  });

  late RecordingDiagnostics recorder;
  late TrackedHarness h;

  setUp(() async {
    recorder = RecordingDiagnostics.install();
    h = await TrackedHarness.open();
  });

  test('a bound key walks waiting, sending, sent, then none once the alias '
      'applies, its local picture kept', () async {
    final key = keyOf('w1');
    final seen = h.record(key);

    final job = await h.publish(['w1']);
    await h.stepUntil(() => h.valueOf(key) == AssetTransfer.sent);
    expect(job.snapshot.state, const PublishJobState.publishing());

    expect(seen.first, AssetTransfer.none);
    expect(
      seen[1],
      isA<AssetTransfer$Waiting>().having((w) => w.upload, 'upload', true),
    );
    expect(seen.last, AssetTransfer.sent);
    final sending = seen.sublist(2, seen.length - 1);
    expect(sending, isNotEmpty);
    expect(sending, everyElement(isA<AssetTransfer$Sending>()));
    final sent = [
      for (final value in sending) (value as AssetTransfer$Sending).sent,
    ];
    expect(sent, orderedEquals([...sent]..sort()));
    expect((sending.last as AssetTransfer$Sending).total, 3 * part);

    await h.answer();

    expect(job.snapshot.aliasesApplied, isTrue);
    expect(seen.last, AssetTransfer.none);
    expect(
      h.store.store.contains(BytesCacheKey(key.encoded)),
      isTrue,
      reason: 'the local picture stays',
    );
    expect(
      await h.store.store.read(BytesCacheKey(serverKeyOf('w1').encoded)),
      Uint8List.fromList(const [1, 2, 3]),
    );
  });

  test(
    "an item still to prepare reads waiting to send from its job's start, as an "
    'upload accepted and not started: queued behind the others or being '
    'prepared, never none until it is sent',
    () async {
      final preparation = FakeMediaPreparation();
      final p = await TrackedHarness.open(preparation: preparation);
      final key = keyOf('p1');
      final seen = p.record(key);

      p.transfers.publish(
        requestOf([
          itemOf(
            'p1',
            PublishSource.prepare(inputOf(10), const PreparationIntent.photo()),
          ),
        ], tag: 'chat:1:m2'),
      );
      await pumpEventQueue();

      expect(p.valueOf(key), const AssetTransfer.waitingToSend(10));
      preparation.last.report(0.5);
      await pumpEventQueue();
      expect(p.valueOf(key), const AssetTransfer.waitingToSend(10));

      preparation.last.complete();
      await pumpEventQueue();
      await p.stepUntil(() => p.valueOf(key) == AssetTransfer.sent);

      expect(seen.first, AssetTransfer.none);
      expect(seen[1], isA<AssetTransfer$Waiting>());
      expect(
        seen.skip(1).whereType<AssetTransfer$None>(),
        isEmpty,
        reason: 'no frame without the ring before it is sent',
      );
    },
  );

  test('an item read at any moment from its preparation to its queued '
      'upload waits to send: its ring never goes out in the hand-over, when '
      'its upload ids are journaled before its upload is queued', () async {
    final preparation = FakeMediaPreparation();
    final p = await TrackedHarness.open(preparation: preparation);
    final key = keyOf('h1');
    p.transfers.publish(
      requestOf([
        itemOf(
          'h1',
          PublishSource.prepare(inputOf(10), const PreparationIntent.photo()),
        ),
      ], tag: 'chat:1:m4'),
    );
    await pumpEventQueue();
    expect(p.valueOf(key), const AssetTransfer.waitingToSend(10));

    preparation.last.complete();
    // Read live after every microtask, as a watcher told by another item's
    // change would read it.
    final read = <AssetTransfer>[];
    for (var turn = 0; turn < 2000; turn++) {
      read.add(p.valueOf(key));
      if (read.last is AssetTransfer$Sending) break;
      await Future<void>.microtask(() {});
    }

    expect(read.whereType<AssetTransfer$None>(), isEmpty, reason: '$read');
    expect(read.first, isA<AssetTransfer$Waiting>());
    expect(
      read.whereType<AssetTransfer$Waiting>(),
      everyElement(
        isA<AssetTransfer$Waiting>().having((w) => w.upload, 'upload', true),
      ),
    );
  });

  test('cancel of an item still to prepare drops it from its job, as an '
      "uploading item's does", () async {
    final preparation = FakeMediaPreparation();
    final p = await TrackedHarness.open(preparation: preparation);
    final job = p.transfers.publish(
      requestOf([
        itemOf(
          'q1',
          PublishSource.prepare(inputOf(10), const PreparationIntent.photo()),
        ),
        itemOf('q2', PublishSource.prepared(preparedOf(3 * part))),
      ], tag: 'chat:1:m3'),
    );
    await pumpEventQueue();

    p.tracked.cancel(keyOf('q1'));
    await pumpEventQueue();

    expect([for (final item in job.snapshot.items) item.itemId], ['q2']);
    expect(p.valueOf(keyOf('q1')), AssetTransfer.none);
  });

  test('an upload on its own reads sent at once into none: it has no '
      'publish to wait for', () async {
    final key = keyOf('solo');
    final seen = h.record(key);
    h.transport.holdParts = false;

    h.transfers.upload(
      itemOf('solo', PublishSource.prepared(preparedOf(2 * part))),
    );
    await pumpEventQueue();
    await h.uploads.settle();
    await pumpEventQueue();

    expect(seen.last, AssetTransfer.none);
    expect(seen.whereType<AssetTransfer$Sending>(), isNotEmpty);
  });

  test("an item whose upload is reused reads sent from its job's start "
      'while its job waits for the rest of its items and for its publish, '
      'as an uploaded item does, then none once the alias applies', () async {
    PublishItem item(String id) => itemOf(
      id,
      PublishSource.prepared(preparedOf(2 * part)),
      fingerprint: 'asset-$id',
    );
    // Sent once: the reuse table keeps its upload.
    h.transfers.publish(requestOf([item('r1')], tag: 'chat:1:m1'));
    await pumpEventQueue();
    await h.stepUntil(() => h.valueOf(keyOf('r1')) == AssetTransfer.sent);
    await h.answer();
    expect(h.valueOf(keyOf('r1')), AssetTransfer.none);

    // Sent again beside a new item, in one message.
    final reused = keyOf('r1');
    final seen = h.record(reused);
    final job = h.transfers.publish(
      requestOf([item('r1'), item('n1')], tag: 'chat:1:m2'),
    );
    await pumpEventQueue();

    expect(
      job.snapshot.item('r1')!.state,
      isA<PublishItemState$Uploaded>(),
      reason: 'the upload is reused',
    );
    expect(h.valueOf(reused), AssetTransfer.sent);
    await h.stepUntil(() => h.valueOf(keyOf('n1')) == AssetTransfer.sent);
    expect(h.valueOf(reused), AssetTransfer.sent, reason: 'publish held');

    await h.answer();
    expect(job.snapshot.aliasesApplied, isTrue);
    expect(h.valueOf(reused), AssetTransfer.none);
    // Before the reuse lookup answers, the item waits to send as any item
    // of a message on its way does; it never reads an upload of its own.
    expect(seen.whereType<AssetTransfer$Sending>(), isEmpty);
    expect(seen.reversed.take(2), [AssetTransfer.none, AssetTransfer.sent]);
  });

  test('cancel of an item whose upload is reused drops it from its job, as '
      "a sent item's does", () async {
    PublishItem item(String id) => itemOf(
      id,
      PublishSource.prepared(preparedOf(2 * part)),
      fingerprint: 'asset-$id',
    );
    h.transfers.publish(requestOf([item('c1')], tag: 'chat:1:m1'));
    await pumpEventQueue();
    await h.stepUntil(() => h.valueOf(keyOf('c1')) == AssetTransfer.sent);
    await h.answer();

    final job = h.transfers.publish(
      requestOf([item('c1'), item('c2')], tag: 'chat:1:m2'),
    );
    await pumpEventQueue();
    expect(h.valueOf(keyOf('c1')), AssetTransfer.sent);

    h.tracked.cancel(keyOf('c1'));
    await pumpEventQueue();

    expect(job.snapshot.items.map((item) => item.itemId), ['c2']);
    expect(h.valueOf(keyOf('c1')), AssetTransfer.none);
  });

  test('a system pause holds the ring where it was, and cancel still '
      'works', () async {
    final key = keyOf('p1');
    final job = await h.publish(['p1']);
    await h.step();
    await h.step();
    final held = h.valueOf(key);
    expect(held, isA<AssetTransfer$Sending>());

    expect(h.transfers.debugSimulateSystemInterruption(), greaterThan(0));
    await pumpEventQueue();
    expect(
      job.snapshot.state,
      const PublishJobState.paused(PauseReason.systemInterrupted),
    );
    expect(h.valueOf(key), held);
    await h.step();
    expect(h.valueOf(key), held);

    h.tracked.cancel(key);
    await pumpEventQueue();
    expect(h.valueOf(key), AssetTransfer.none);
    expect(job.snapshot.items, isEmpty);
  });

  test('a user pause reads awaitingUser; download resumes the upload, not '
      'a download', () async {
    final key = keyOf('u1');
    await h.publish(['u1']);
    await h.step();
    final upload = (await h.transfers.watch().first).firstWhere(
      (job) => job.key == key,
    );

    h.transfers.pause(upload.id);
    await pumpEventQueue();
    expect(h.valueOf(key), isA<AssetTransfer$AwaitingUser>());

    h.tracked.download(key);
    await pumpEventQueue();
    await h.step();
    expect(h.valueOf(key), isA<AssetTransfer$Sending>());
    expect(
      (await h.transfers.watch().first).where(
        (job) => job.direction == TransferDirection.download,
      ),
      isEmpty,
    );
  });

  test('a failed upload reads failed; download retries the item', () async {
    final key = keyOf('f1');
    h.transport.failOpen(
      error: const UploadTransportException('refused', status: 403),
    );
    final job = await h.publish(['f1']);
    await pumpEventQueue();
    expect(
      h.valueOf(key),
      isA<AssetTransfer$Failed>().having(
        (failed) => failed.kind,
        'kind',
        AssetFailureKind.permanent,
      ),
    );
    expect(job.snapshot.state, isA<PublishJobState$Failed>());

    h.tracked.download(key);
    await pumpEventQueue();
    await h.stepUntil(() => h.valueOf(key) == AssetTransfer.sent);
  });

  group('cancel from the cell', () {
    test('drops that item, which the owner sees in watchJobs, and the rest '
        'publish', () async {
      final job = await h.publish(['a', 'b']);
      final listed = <List<PublishJobSnapshot>>[];
      final watching = h.transfers
          .watchJobs(const PublishJobFilter(tagPrefix: 'chat:1:'))
          .listen(listed.add);
      addTearDown(watching.cancel);
      await h.step();
      expect(h.valueOf(keyOf('a')), isA<AssetTransfer$Sending>());

      h.tracked.cancel(keyOf('a'));
      // A burst of taps: the item went with the first.
      h.tracked.cancel(keyOf('a'));
      await pumpEventQueue();

      expect(h.valueOf(keyOf('a')), AssetTransfer.none);
      expect(listed.last.single.items.map((item) => item.itemId), ['b']);
      expect(
        (await h.transfers.watch().first).where((j) => j.key == keyOf('a')),
        isEmpty,
      );
      expect(recorder.whereOp(PublishOp.itemRemoved), [
        isMpxEvent(
          jobId: job.id,
          itemId: 'a',
          mediaKey: keyOf('a'),
          tag: 'chat:1:m1',
          fields: {'by': 'cell'},
        ),
      ]);

      await h.stepUntil(() => h.valueOf(keyOf('b')) == AssetTransfer.sent);
      await h.answer();
      expect(h.publisher.calls.single.items.keys, ['b']);
      expect(h.valueOf(keyOf('b')), AssetTransfer.none);
    });

    test('of the last item leaves the job awaiting its owner', () async {
      final job = await h.publish(['only']);
      await h.step();

      h.tracked.cancel(keyOf('only'));
      await pumpEventQueue();

      final listed = await h.transfers
          .watchJobs(const PublishJobFilter(tagPrefix: 'chat:1:'))
          .first;
      expect(listed.single.id, job.id);
      expect(listed.single.state, const PublishJobState.awaitingOwner());
      expect(listed.single.items, isEmpty);
      expect(h.valueOf(keyOf('only')), AssetTransfer.none);
      expect(h.publisher.calls, isEmpty);
    });

    test('once sent, while the publish runs, drops the item too', () async {
      final job = await h.publish(['s1', 's2']);
      await h.stepUntil(() => h.valueOf(keyOf('s1')) == AssetTransfer.sent);

      h.tracked.cancel(keyOf('s1'));
      await pumpEventQueue();

      expect(job.snapshot.items.map((item) => item.itemId), ['s2']);
      expect(h.valueOf(keyOf('s1')), AssetTransfer.none);
    });
  });

  group('diagnostics', () {
    test('binding.mapped names the upload, its state and the value, once '
        'per change, with no path in fields', () async {
      final key = keyOf('d1');
      h.record(key);
      final job = await h.publish(['d1']);
      await h.stepUntil(() => h.valueOf(key) == AssetTransfer.sent);
      await h.answer();

      final mapped = recorder.whereOp(BindingOp.mapped);
      // Waiting first names the publish job: its uploads are not made yet.
      expect(mapped.first.jobId, job.id);
      final upload = mapped[1].jobId;
      expect(upload, startsWith('u-'));
      expect(
        mapped.skip(1),
        everyElement(
          isMpxEvent(
            level: MpxEventLevel.trace,
            jobId: upload,
            itemId: 'd1',
            mediaKey: key,
          ),
        ),
      );
      final transfers = [for (final e in mapped) e.fields['transfer']];
      expect(transfers.first, 'waitingToSend');
      expect(transfers.skip(1).takeWhile((t) => t == 'sending'), isNotEmpty);
      expect(transfers.sublist(transfers.length - 2), ['sent', 'none']);
      expect(mapped.last.fields['state'], 'completed');
      for (final event in mapped) {
        expect(event.fields.values.join(' '), isNot(contains('/prepared')));
      }
      expect(job.snapshot.aliasesApplied, isTrue);
    });
  });
}

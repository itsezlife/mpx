import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_transfer/mpx_transfer.dart';
import 'package:mpx_transfer/testing.dart';

import '../upload/upload_support.dart';
import 'publish_support.dart';

void main() {
  test('an item names the media it is sent as from the end of its '
      'preparation until it is uploaded', () async {
    final transport = fakeTransport(holdParts: true);
    final preparation = FakeMediaPreparation();
    final h = await publishing([transport], preparation: preparation);
    h.transfers.registerPublisher(publisherId, FakePublisher());
    final input = inputOf(500);
    final job = h.transfers.publish(
      requestOf([
        itemOf(
          'photo',
          PublishSource.prepare(input, const PreparationIntent.photo()),
        ),
      ]),
    );
    await pumpEventQueue();
    expect(job.snapshot.item('photo')!.sent, isNull, reason: 'preparing');

    preparation.last.complete();
    await pumpEventQueue();
    final uploading = job.snapshot.item('photo')!;
    expect(uploading.state, isA<PublishItemState$Uploading>());
    expect(uploading.sent?.path, '${input.path}.prepared');
    expect(uploading.sent?.isOriginal, isFalse);

    transport.holdParts = false;
    transport.ack(0);
    await pumpEventQueue();
    expect(job.snapshot.item('photo')!.state, isA<PublishItemState$Uploaded>());
    expect(job.snapshot.item('photo')!.sent, isNull, reason: 'uploaded');
  });

  test('an item the host prepared names that media while it waits, and a '
      'remote item names none', () async {
    final h = await publishing([fakeTransport(holdParts: true)]);
    final prepared = preparedOf(30, kind: PreparedKind.video);
    final job = h.transfers.publish(
      requestOf([
        itemOf('file', PublishSource.prepared(prepared)),
        itemOf('remote', const PublishSource.remote()),
      ]),
    );
    expect(job.snapshot.item('file')!.sent?.path, prepared.path);
    expect(job.snapshot.item('remote')!.sent, isNull);
    await pumpEventQueue();
    expect(job.snapshot.item('file')!.sent?.path, prepared.path);
  });

  test('the media survives a kill mid upload: the restarted job names it '
      'from its journal', () async {
    final transport = fakeTransport(holdParts: true);
    final preparation = FakeMediaPreparation(onPrepare: (h) => h.complete());
    final h = await publishing([transport], preparation: preparation);
    final input = inputOf(500);
    final job = h.transfers.publish(
      requestOf([
        itemOf(
          'a',
          PublishSource.prepare(input, const PreparationIntent.video()),
        ),
      ]),
    );
    await pumpEventQueue();
    await h.settle();
    await h.kill();
    await pumpEventQueue();
    expect(
      h.transfers.publishJob(job.id)!.snapshot.item('a')!.sent?.path,
      '${input.path}.prepared',
    );
  });
}

/// A failed upload whose prepared file is gone, retried without a source: the
/// item is prepared again from what its job holds.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_transfer/mpx_transfer.dart';
import 'package:mpx_transfer/testing.dart';

import '../upload/upload_support.dart';
import 'publish_support.dart';

const _video = PreparationIntent.video();
const _lost = PublishItemState.failed(
  stage: PublishStage.upload,
  reason: PublishFailureReason('sourceLost'),
  retryable: true,
);

PreparationInput _edited() {
  final input = inputOf(500);
  return PreparationInput(
    input.path,
    byteSize: input.byteSize,
    edits: PreparationEdits(
      recipe: EditRecipe(
        source: const RecipeSource(
          MediaDimensions(100, 100),
          duration: Duration(seconds: 9),
        ),
        video: const VideoPart(muted: true),
      ),
      directory: '/edits',
    ),
  );
}

void main() {
  late FakeUploadTransport transport;
  late FakeMediaPreparation preparation;

  List<(PreparationInput, PreparationIntent)> asked() => [
    for (final handle in preparation.handles) (handle.input, handle.intent),
  ];

  // A job whose item [input] was prepared, and whose file then went.
  Future<(UploadsHarness, PublishJob)> lostAfterPreparing(
    PreparationInput input,
  ) async {
    transport = fakeTransport();
    preparation = FakeMediaPreparation();
    final h = await publishing([transport], preparation: preparation);
    h.transfers.registerPublisher(publisherId, FakePublisher());
    final job = h.transfers.publish(
      requestOf([itemOf('a', PublishSource.prepare(input, _video))]),
    );
    await pumpEventQueue();
    sourceFiles.delete('${input.path}.prepared');
    preparation.last.complete();
    await pumpEventQueue();
    expect(job.snapshot.item('a')!.state, _lost);
    preparation.onPrepare = (handle) => handle.complete();
    // The next preparation writes the file again.
    sourceFiles.put('${input.path}.prepared', size: preparedSize);
    return (h, job);
  }

  final retries = <String, bool Function(UploadsHarness h, PublishJob job)>{
    'retry': (_, job) => job.retry(),
    'retryItem': (_, job) => job.retryItem('a'),
    'the status control of a cell': (h, _) {
      h.transfers.tracked.download(keyOf('a'));
      return true;
    },
  };
  for (final MapEntry(key: name, value: retry) in retries.entries) {
    test('$name prepares it again, with its edits', () async {
      final input = _edited();
      final (h, job) = await lostAfterPreparing(input);
      expect(retry(h, job), isTrue);
      await pumpEventQueue();
      expect(asked(), [(input, _video), (input, _video)]);
      expect(job.snapshot.state, const PublishJobState.completed(null));
      // Nothing of the lost file's upload is left for a cell to read.
      expect(h.transfers.tracked.watch(keyOf('a')).value, AssetTransfer.none);
    });
  }

  test('several lost in one job are all prepared again by one retry', () async {
    transport = fakeTransport();
    preparation = FakeMediaPreparation();
    final h = await publishing([transport], preparation: preparation);
    h.transfers.registerPublisher(publisherId, FakePublisher());
    final inputs = [_edited(), _edited(), _edited()];
    final job = h.transfers.publish(
      requestOf([
        for (final (index, input) in inputs.indexed)
          itemOf('$index', PublishSource.prepare(input, _video)),
      ]),
    );
    await pumpEventQueue();
    for (final input in inputs) {
      sourceFiles.delete('${input.path}.prepared');
    }
    for (final handle in preparation.handles) {
      handle.complete();
    }
    await pumpEventQueue();
    expect(job.snapshot.state, isA<PublishJobState$Failed>());
    preparation.onPrepare = (handle) {
      sourceFiles.put('${handle.input.path}.prepared', size: preparedSize);
      handle.complete();
    };
    expect(job.retry(), isTrue);
    await pumpEventQueue();
    expect(job.snapshot.state, const PublishJobState.completed(null));
    expect(preparation.handles, hasLength(6));
  });

  test('after a restart too', () async {
    final input = _edited();
    final (h, job) = await lostAfterPreparing(input);
    await h.kill();
    h.transfers.registerPublisher(publisherId, FakePublisher());
    await pumpEventQueue();
    expect(h.transfers.publishJob(job.id)!.retry(), isTrue);
    await pumpEventQueue();
    expect(asked(), [(input, _video), (input, _video)]);
  });

  test('another file never stands in for one with edits', () async {
    final input = _edited();
    final (_, job) = await lostAfterPreparing(input);
    sourceFiles.put('/picked.mov', size: 7);
    expect(
      job.retryItem('a', source: SourceBytes.file('/picked.mov', size: 7)),
      isFalse,
    );
    await pumpEventQueue();
    expect(job.snapshot.item('a')!.state, _lost);
    expect(transport.opens, isEmpty);
  });

  test('without edits another file is taken as before', () async {
    final (_, job) = await lostAfterPreparing(inputOf(500));
    sourceFiles.put('/picked.mov', size: 7);
    expect(
      job.retryItem('a', source: SourceBytes.file('/picked.mov', size: 7)),
      isTrue,
    );
    await pumpEventQueue();
    expect(transport.finishes.single.finalSize, 7);
    expect(preparation.handles, hasLength(1));
  });

  test('a file still there goes on uploading, not prepared again', () async {
    final input = _edited();
    transport = fakeTransport()
      ..failOpen(error: const UploadTransportException('no'));
    preparation = FakeMediaPreparation(
      onPrepare: (handle) => handle.complete(),
    );
    final h = await publishing([transport], preparation: preparation);
    h.transfers.registerPublisher(publisherId, FakePublisher());
    final job = h.transfers.publish(
      requestOf([itemOf('a', PublishSource.prepare(input, _video))]),
    );
    await pumpEventQueue();
    expect(job.snapshot.item('a')!.state, isA<PublishItemState$Failed>());
    expect(job.retry(), isTrue);
    await pumpEventQueue();
    expect(preparation.handles, hasLength(1));
  });
}

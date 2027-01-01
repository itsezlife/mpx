import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_speech/mpx_speech.dart';
import 'package:mpx_speech/testing.dart';

const _en = SpokenLanguage('en');
const _de = SpokenLanguage('de');
const _uz = SpokenLanguage('uz');

/// A policy without waits, so that a break is a failure at once.
const _atOnce = SpeechFetchPolicy(goesOnAfter: []);

void main() {
  late FakeSpeechModelSource source;
  late FakeSpeechModelStorage storage;
  late SpeechModelStore store;
  late List<Object> errors;
  late SpeechFetchConditions conditions;

  Future<SpeechModelStore> start({
    SpeechFetchPolicy policy = _atOnce,
    Future<int> Function()? engineVersion,
  }) async {
    store = SpeechModelStore(
      storage: storage,
      source: source,
      policy: policy,
      conditions: () => conditions,
      engineVersion: engineVersion,
      onError: (error, _) => errors.add(error),
    );
    addTearDown(store.dispose);
    await pumpEventQueue();
    return store;
  }

  /// Lets everything arrive.
  Future<void> arrive() async {
    await pumpEventQueue();
    while (source.reading.isNotEmpty) {
      source.arrive();
      await pumpEventQueue();
    }
  }

  SpeechModelStatus statusOf(SpokenLanguage language) =>
      store.state.value.modelOf(language)!.status;

  setUp(() {
    source = FakeSpeechModelSource();
    storage = FakeSpeechModelStorage();
    errors = [];
    conditions = const SpeechFetchConditions();
  });

  SpeechModelsContract.run(() async {
    await start();
    return SpeechModelsHarness(
      models: store,
      arrive: ({required all}) => all ? arrive() : source.arrive(10),
      fail: source.fail,
      offerUpdates: () async {
        source.files = [
          for (final file in source.files!)
            FakeSpeechModelSource.file(
              file.id,
              kind: file.kind,
              languages: [for (final language in file.languages) language.tag],
              size: file.size + 20,
              revision: 2,
            ),
        ];
        store.refresh();
      },
    );
  });

  group('a download', () {
    test('goes on where it was after a restart', () async {
      await start();
      store.download(_en);
      await pumpEventQueue();
      source.arrive(300);
      await pumpEventQueue();
      store.dispose();
      await pumpEventQueue();

      await start();
      expect(
        statusOf(_en),
        const SpeechModelStatus.paused(
          SpeechDownload(received: 300, total: 1000),
        ),
      );
      source.reads.clear();
      store.download(_en);
      await pumpEventQueue();
      expect(source.reads, [(id: 'shared', offset: 300)]);
      await arrive();
      expect(statusOf(_en), const SpeechModelStatus.ready());
      final shared = source.files!.firstWhere((file) => file.id == 'shared');
      expect(
        await storage.dataOf(shared.sha256).read(),
        FakeSpeechModelSource.bytesOf(shared),
      );
    });

    test('that breaks goes on by itself, as often as the policy says', () {
      fakeAsync((time) {
        unawaited(
          start(
            policy: const SpeechFetchPolicy(
              goesOnAfter: [Duration(seconds: 1), Duration(seconds: 5)],
            ),
          ),
        );
        time.flushMicrotasks();
        store.download(_uz);
        time.flushMicrotasks();
        source
          ..arrive(10)
          ..fail();
        time.elapse(const Duration(milliseconds: 999));
        expect(source.reading, isEmpty);
        time.elapse(const Duration(milliseconds: 1));
        expect(source.reads, contains((id: 'detector', offset: 10)));
        source.fail();
        time.elapse(const Duration(seconds: 5));
        // What it brings gives it all the waits again.
        source
          ..arrive(10)
          ..fail();
        time.elapse(const Duration(seconds: 1));
        source.fail();
        time.elapse(const Duration(seconds: 5));
        expect(source.reads, contains((id: 'detector', offset: 20)));
        expect(statusOf(_uz), isA<SpeechModelStatus$Downloading>());
        source.fail();
        time.flushMicrotasks();
        expect(statusOf(_uz), const SpeechModelStatus.absent(hasFailed: true));
        expect(source.reading, isEmpty);
      });
    });

    test('that stalls counts as broken', () {
      fakeAsync((time) {
        unawaited(start());
        time.flushMicrotasks();
        store.download(_uz);
        time.elapse(const Duration(seconds: 119));
        expect(statusOf(_uz), isA<SpeechModelStatus$Downloading>());
        time.elapse(const Duration(seconds: 1));
        expect(statusOf(_uz), const SpeechModelStatus.absent(hasFailed: true));
        expect(source.reading, isEmpty);
        expect(errors.single, isA<TimeoutException>());
      });
    });

    test('of a file with a wrong hash is thrown away, and not tried again '
        'until the next start', () async {
      await start();
      source.broken.add('shared');
      store.download(_en);
      await arrive();
      expect(statusOf(_en), const SpeechModelStatus.absent(hasFailed: true));
      expect(storage.parts, isEmpty);
      expect(errors.single, isA<SpeechModelBroken>());

      source.broken.clear();
      source.reads.clear();
      store.download(_en);
      await arrive();
      expect(source.reads, isEmpty);
      expect(statusOf(_en), const SpeechModelStatus.absent(hasFailed: true));

      store.dispose();
      await start();
      store.download(_en);
      await arrive();
      expect(statusOf(_en), const SpeechModelStatus.ready());
    });

    test('that brings more than there should be is no good', () async {
      source.files = [
        for (final file in source.files!)
          if (file.id == 'detector')
            SpeechModelFile.checked(
              id: file.id,
              kind: file.kind,
              version: 1,
              size: file.size - 1,
              sha256: file.sha256,
              location: file.location,
            )
          else
            file,
      ];
      final bytes = StreamController<List<int>>();
      addTearDown(bytes.close);
      store = SpeechModelStore(
        storage: storage,
        source: _OneStream(source.files!, bytes.stream),
        onError: (error, _) => errors.add(error),
      );
      await pumpEventQueue();
      store.download(_en);
      await pumpEventQueue();
      bytes.add(List.filled(40, 0));
      await pumpEventQueue();
      expect(errors.single, isA<SpeechModelBroken>());
      expect(statusOf(_en), const SpeechModelStatus.absent(hasFailed: true));
      store.dispose();
    });

    test('without space fails and keeps what it has', () async {
      await start();
      store.download(_en);
      await pumpEventQueue();
      source.arrive(10);
      await pumpEventQueue();
      storage.isFull = true;
      source.arrive(10);
      await pumpEventQueue();
      expect(statusOf(_en), const SpeechModelStatus.absent(hasFailed: true));
      expect(source.reading, isEmpty);
      storage.isFull = false;
      source.reads.clear();
      store.download(_en);
      await pumpEventQueue();
      expect(source.reads, [
        (id: 'detector', offset: 10),
        (id: 'identifier', offset: 10),
        (id: 'shared', offset: 10),
      ]);
      await arrive();
      expect(statusOf(_en), const SpeechModelStatus.ready());
    });

    test('is one for two models that need the same file', () async {
      await start();
      store
        ..download(_en)
        ..download(_uz);
      await pumpEventQueue();
      expect(source.reading, ['detector', 'identifier', 'shared', 'own']);
      // One lets go; the other still waits.
      store.pause(_en);
      await pumpEventQueue();
      expect(source.reading, ['detector', 'identifier', 'own']);
      await arrive();
      expect(statusOf(_uz), const SpeechModelStatus.ready());
      expect(statusOf(_en), isA<SpeechModelStatus$Paused>());
      expect(source.reads.map((read) => read.id), [
        'detector',
        'identifier',
        'shared',
        'own',
      ]);
    });

    test('asked for again while it stops goes on', () async {
      await start();
      store.download(_en);
      await pumpEventQueue();
      source.arrive(10);
      await pumpEventQueue();
      store
        ..pause(_en)
        ..download(_en);
      await arrive();
      expect(statusOf(_en), const SpeechModelStatus.ready());
    });

    test('tells how far it is, the identifier and the detector with it', () {
      fakeAsync((time) {
        unawaited(start());
        time.flushMicrotasks();
        store.download(_en);
        time.flushMicrotasks();
        expect(
          statusOf(_en),
          const SpeechModelStatus.downloading(
            SpeechDownload(received: 0, total: 1100),
          ),
        );
        source.arrive(null, 'detector');
        time.flushMicrotasks();
        source.arrive(30, 'identifier');
        time.flushMicrotasks();
        store.pause(_en);
        time.flushMicrotasks();
        expect(
          statusOf(_en),
          const SpeechModelStatus.paused(
            SpeechDownload(received: 70, total: 1100),
          ),
        );
      });
    });
  });

  group('the size of a model', () {
    int sizeOf(SpokenLanguage language) =>
        store.state.value.modelOf(language)!.size;

    test('counts what comes along, before its first download and during '
        'it', () async {
      source.files = [
        ...source.files!,
        // Comes behind it and is waited for by nobody.
        FakeSpeechModelSource.file(
          'paragraphs',
          kind: SpeechModelKind.paragraphs,
        ),
      ];
      await start();
      expect(sizeOf(_en), 1100);
      expect(sizeOf(_uz), 600);

      store.download(_en);
      await pumpEventQueue();
      source.arrive(null, 'detector');
      await pumpEventQueue();
      expect(sizeOf(_en), 1100);
      expect(
        statusOf(_en),
        const SpeechModelStatus.downloading(
          SpeechDownload(received: 40, total: 1100),
        ),
      );

      await arrive();
      expect(sizeOf(_en), 1000);
      expect(sizeOf(_uz), 500);
    });

    test('counts an update of what comes along with its own', () async {
      await start();
      store.download(_en);
      await arrive();
      source.files = [
        for (final file in source.files!)
          FakeSpeechModelSource.file(
            file.id,
            kind: file.kind,
            languages: [for (final language in file.languages) language.tag],
            size: file.size + 20,
            revision: 2,
          ),
      ];
      await store.lookAgain();
      expect(
        store.state.value.modelOf(_en)!.update,
        const SpeechModelUpdate(size: 1020 + 60 + 80),
      );
    });
  });

  group('what a recogniser needs', () {
    test('comes with the paragraphs behind it, waited for by nobody', () async {
      source.files = [
        FakeSpeechModelSource.file(
          'paragraphs',
          kind: SpeechModelKind.paragraphs,
        ),
        ...source.files!,
      ];
      await start();
      store.download(_en);
      await pumpEventQueue();
      source.arrive();
      await pumpEventQueue();
      expect(statusOf(_en), const SpeechModelStatus.ready());
      expect(source.reading, ['paragraphs']);
      source.fail();
      await pumpEventQueue();
      expect(statusOf(_en), const SpeechModelStatus.ready());
      expect(source.reads.map((read) => read.id), [
        'detector',
        'identifier',
        'shared',
        'paragraphs',
      ]);
    });

    test('comes side by side: nothing waits for another answer', () async {
      await start();
      store.download(_en);
      await pumpEventQueue();
      expect(source.reading, ['detector', 'identifier', 'shared']);
      source.arrive(40);
      await pumpEventQueue();
      expect(
        statusOf(_en),
        const SpeechModelStatus.downloading(
          SpeechDownload(received: 120, total: 1100),
        ),
      );
      store.pause(_en);
      await pumpEventQueue();
      expect(source.reading, isEmpty);
      store.download(_en);
      await arrive();
      expect(statusOf(_en), const SpeechModelStatus.ready());
    });

    test('without the detector it is not ready, and the rest stops', () async {
      await start();
      store.download(_en);
      await pumpEventQueue();
      source.fail('detector');
      await pumpEventQueue();
      expect(statusOf(_en), const SpeechModelStatus.absent(hasFailed: true));
      expect(source.reading, isEmpty);
    });

    test('without the identifier it is', () async {
      await start();
      store.download(_en);
      await pumpEventQueue();
      source.arrive(null, 'detector');
      await pumpEventQueue();
      expect(source.reading, ['identifier', 'shared']);
      source.fail('identifier');
      await arrive();
      expect(statusOf(_en), const SpeechModelStatus.ready());
      final ready =
          await store.deliver(modelId: const SpeechModelId('shared')).first
              as SpeechModelDelivery$Ready;
      expect(ready.files.identifier, isNull);
    });

    test(
      'goes with the last model, and stays while there is another',
      () async {
        await start();
        store
          ..download(_en)
          ..download(_uz);
        await arrive();
        store.delete(_uz);
        await pumpEventQueue();
        expect(storage.files, hasLength(3));
        store.delete(_de);
        await pumpEventQueue();
        expect(storage.files, isEmpty);
      },
    );
  });

  group('a newer revision', () {
    List<SpeechModelFile> newer() => [
      for (final file in FakeSpeechModelSource.sample)
        if (file.id == 'shared')
          FakeSpeechModelSource.file(
            'shared',
            languages: ['en', 'de'],
            size: 1200,
            revision: 2,
          )
        else
          file,
    ];

    Future<void> withUpdate() async {
      await start();
      store.download(_en);
      await arrive();
      source.files = newer();
      store.refresh();
      await pumpEventQueue();
      source.reads.clear();
    }

    test(
      'takes the place of the file once it is in, also over a restart',
      () async {
        await withUpdate();
        final old = FakeSpeechModelSource.sample[2].sha256;
        final next = source.files![2].sha256;
        expect(
          store.state.value.modelOf(_en)!.update,
          const SpeechModelUpdate(size: 1200),
        );
        store.download(_en);
        await pumpEventQueue();
        source.arrive(500);
        await pumpEventQueue();
        expect(storage.files, contains(old));
        store.dispose();
        await pumpEventQueue();

        await start();
        expect(
          store.state.value.modelOf(_en)!.update!.status,
          const SpeechModelStatus.paused(
            SpeechDownload(received: 500, total: 1200),
          ),
        );
        expect(statusOf(_en), const SpeechModelStatus.ready());
        store.download(_en);
        await arrive();
        expect(store.state.value.modelOf(_en)!.update, isNull);
        expect(storage.files, contains(next));
        expect(storage.files, isNot(contains(old)));
      },
    );

    test('that is no good leaves the old one serving', () async {
      await withUpdate();
      source.broken.add('shared');
      store.download(_en);
      await arrive();
      final model = store.state.value.modelOf(_en)!;
      expect(model.status, const SpeechModelStatus.ready());
      expect(
        model.update!.status,
        const SpeechModelStatus.absent(hasFailed: true),
      );
      expect(storage.files, contains(FakeSpeechModelSource.sample[2].sha256));
    });

    test('comes behind the old one when a recogniser asks', () async {
      await withUpdate();
      final old = FakeSpeechModelSource.sample[2].sha256;
      final states = await store
          .deliver(modelId: const SpeechModelId('shared'))
          .toList();
      expect(
        (states.single as SpeechModelDelivery$Ready).files.recogniser!.sha256,
        old,
      );
      await pumpEventQueue();
      expect(source.reading, ['shared']);
      await arrive();
      expect(storage.files, isNot(contains(old)));
    });

    test('does not come by itself where the policy is against it', () async {
      await withUpdate();
      conditions = const SpeechFetchConditions(network: SpeechNetwork.metered);
      await store.deliver(modelId: const SpeechModelId('shared')).toList();
      await pumpEventQueue();
      expect(source.reads, isEmpty);
    });

    test('of a part nobody offers any more is cleared away', () async {
      await start();
      store.download(_en);
      await pumpEventQueue();
      source.arrive(100);
      await pumpEventQueue();
      store.pause(_en);
      source.files = newer();
      store.refresh();
      await pumpEventQueue();
      expect(storage.parts, isEmpty);
      expect(statusOf(_en), const SpeechModelStatus.absent());
    });
  });

  group('a delivery', () {
    test('fetches what is needed and tells how far it is', () async {
      await start(policy: _atOnce.copyWith(tellsEvery: Duration.zero));
      final states = <SpeechModelDelivery>[];
      final done = store
          .deliver(modelId: const SpeechModelId('own'))
          .forEach(states.add);
      await pumpEventQueue();
      source.arrive(20, 'own');
      await arrive();
      await done;
      expect(
        states.first,
        const SpeechModelDelivery.arriving(
          SpeechDownload(received: 0, total: 600),
        ),
      );
      expect(
        states,
        contains(
          const SpeechModelDelivery.arriving(
            SpeechDownload(received: 20, total: 600),
          ),
        ),
      );
      final ready = states.last as SpeechModelDelivery$Ready;
      expect(
        ready.files.recogniser!.sha256,
        FakeSpeechModelSource.sample.last.sha256,
      );
      expect(ready.files.identifier, isNotNull);
    });

    test('two who wait share one', () async {
      await start();
      final first = store.deliver(modelId: const SpeechModelId('own')).last;
      final second = store
          .deliver(modelId: const SpeechModelId('own'), isAsked: true)
          .last;
      await arrive();
      expect(await first, isA<SpeechModelDelivery$Ready>());
      expect(await second, await first);
      expect(source.reads.map((read) => read.id), [
        'detector',
        'identifier',
        'own',
      ]);
    });

    test('of the identifier alone', () async {
      await start();
      final last = store.deliver().last;
      await arrive();
      final files = (await last as SpeechModelDelivery$Ready).files;
      expect(files.recogniser, isNull);
      expect(files.identifier, isNotNull);
      expect(source.reads.map((read) => read.id), ['detector', 'identifier']);
      expect(store.state.value.hasModels, isFalse);
    });

    test('asked for before the list is here waits for it', () async {
      store = SpeechModelStore(storage: storage, source: source);
      addTearDown(store.dispose);
      final last = store.deliver(modelId: const SpeechModelId('own')).last;
      await arrive();
      expect(await last, isA<SpeechModelDelivery$Ready>());
    });

    test('that nobody listens to any more arrives all the same', () async {
      await start();
      await store.deliver(modelId: const SpeechModelId('own')).first;
      await arrive();
      expect(statusOf(_uz), const SpeechModelStatus.ready());
    });

    Future<SpeechDeliveryFailure> failureOf({
      String modelId = 'own',
      bool isAsked = false,
    }) async {
      final last = store
          .deliver(modelId: SpeechModelId(modelId), isAsked: isAsked)
          .last;
      await pumpEventQueue();
      return (await last as SpeechModelDelivery$Failed).reason;
    }

    test(
      'is refused where it may not be fetched, unless a person asks',
      () async {
        await start(policy: SpeechFetchPolicy.whenAsked);
        expect(await failureOf(), SpeechDeliveryFailure.notAllowed);
        expect(source.reads, isEmpty);
        final asked = store
            .deliver(modelId: const SpeechModelId('own'), isAsked: true)
            .last;
        await arrive();
        expect(await asked, isA<SpeechModelDelivery$Ready>());
      },
    );

    test('leaves what a person paused, unless a person asks', () async {
      await start();
      store.download(_uz);
      await pumpEventQueue();
      store.pause(_uz);
      await pumpEventQueue();
      expect(await failureOf(), SpeechDeliveryFailure.notAllowed);
      expect(source.reading, isEmpty);
      final asked = store
          .deliver(modelId: const SpeechModelId('own'), isAsked: true)
          .last;
      await arrive();
      expect(await asked, isA<SpeechModelDelivery$Ready>());
    });

    test('leaves what a person paused before a restart', () async {
      await start();
      store.download(_uz);
      await pumpEventQueue();
      source.arrive(10);
      await pumpEventQueue();
      store.pause(_uz);
      await pumpEventQueue();
      store.dispose();

      await start();
      expect(statusOf(_uz), isA<SpeechModelStatus$Paused>());
      source.reads.clear();
      expect(await failureOf(), SpeechDeliveryFailure.notAllowed);
      expect(source.reads, isEmpty);

      // Asked for, it is not paused any more, also after another restart.
      store.download(_uz);
      await pumpEventQueue();
      source.arrive(10);
      await pumpEventQueue();
      store.dispose();
      await start();
      final last = store.deliver(modelId: const SpeechModelId('own')).last;
      await arrive();
      expect(await last, isA<SpeechModelDelivery$Ready>());
    });

    group('that nobody asked for', () {
      Future<Future<SpeechModelDelivery>> begin() async {
        await start(
          policy: const SpeechFetchPolicy(
            missingOn: {SpeechNetwork.unmetered},
            goesOnAfter: [Duration.zero],
          ),
        );
        final last = store.deliver(modelId: const SpeechModelId('own')).last;
        await pumpEventQueue();
        source.arrive(10);
        await pumpEventQueue();
        return last;
      }

      const spared = [
        SpeechFetchConditions(network: SpeechNetwork.roaming),
        SpeechFetchConditions(isSavingPower: true),
      ];

      test('stops where the rules are against it, and goes on at the next '
          'use', () async {
        for (final now in spared) {
          storage = FakeSpeechModelStorage();
          conditions = const SpeechFetchConditions();
          final last = await begin();
          conditions = now;
          source.arrive(10);
          await pumpEventQueue();
          expect(source.reading, isEmpty);
          expect(
            await last,
            const SpeechModelDelivery.failed(SpeechDeliveryFailure.notAllowed),
          );
          expect(await failureOf(), SpeechDeliveryFailure.notAllowed);

          conditions = const SpeechFetchConditions();
          final next = store.deliver(modelId: const SpeechModelId('own')).last;
          await pumpEventQueue();
          expect(source.reads, contains((id: 'detector', offset: 20)));
          await arrive();
          expect(await next, isA<SpeechModelDelivery$Ready>());
          store.dispose();
        }
      });

      test('does not go on by itself after a break then', () async {
        final last = await begin();
        conditions = spared.first;
        source
          ..reads.clear()
          ..fail();
        await pumpEventQueue();
        expect(source.reads, isEmpty);
        expect(
          await last,
          const SpeechModelDelivery.failed(SpeechDeliveryFailure.notAllowed),
        );
      });

      test('holds out without a network for as long as any', () async {
        final last = await begin();
        conditions = const SpeechFetchConditions(network: SpeechNetwork.none);
        source.fail();
        await pumpEventQueue();
        expect(source.reading, ['detector', 'identifier', 'own']);
        await arrive();
        expect(await last, isA<SpeechModelDelivery$Ready>());
      });

      test('goes on once a person asks for it too', () async {
        final last = await begin();
        final asked = store
            .deliver(modelId: const SpeechModelId('own'), isAsked: true)
            .last;
        conditions = spared.first;
        await arrive();
        expect(await last, isA<SpeechModelDelivery$Ready>());
        expect(await asked, isA<SpeechModelDelivery$Ready>());
      });
    });

    test('of what there is not, or what does not arrive, says so', () async {
      await start();
      expect(
        await failureOf(modelId: 'none'),
        SpeechDeliveryFailure.notOffered,
      );
      final last = store.deliver(modelId: const SpeechModelId('own')).last;
      await pumpEventQueue();
      source.fail();
      await pumpEventQueue();
      expect(
        await last,
        const SpeechModelDelivery.failed(SpeechDeliveryFailure.didNotArrive),
      );
    });

    test('ends when the store is disposed', () async {
      await start();
      final last = store.deliver(modelId: const SpeechModelId('own')).last;
      await pumpEventQueue();
      store.dispose();
      expect(
        await last,
        const SpeechModelDelivery.failed(SpeechDeliveryFailure.unavailable),
      );
      await pumpEventQueue();
      expect(source.reading, isEmpty);
    });
  });

  test(
    'a file an engine cannot load is deleted and not fetched again',
    () async {
      await start();
      store.download(_en);
      await arrive();
      final ready =
          await store.deliver(modelId: const SpeechModelId('shared')).first
              as SpeechModelDelivery$Ready;
      await store.discard(ready.files.recogniser!);
      await pumpEventQueue();
      expect(storage.files, hasLength(2));
      expect(statusOf(_en), const SpeechModelStatus.absent(hasFailed: true));
      source.reads.clear();
      store.download(_en);
      await arrive();
      expect(source.reads, isEmpty);
      // Everything deleted, a person begins anew.
      store
        ..deleteAll()
        ..download(_en);
      await arrive();
      expect(statusOf(_en), const SpeechModelStatus.ready());
    },
  );

  test('deleted in the middle, a model is not here in part', () async {
    await start();
    store.download(_en);
    await pumpEventQueue();
    source.arrive();
    await pumpEventQueue();
    source.arrive();
    await pumpEventQueue();
    source.arrive(300);
    await pumpEventQueue();
    store.delete(_en);
    await pumpEventQueue();
    expect(statusOf(_en), const SpeechModelStatus.absent());
    expect(storage.parts, isEmpty);
    store.refresh();
    await pumpEventQueue();
    expect(statusOf(_en), const SpeechModelStatus.absent());
  });

  test('deleted while it lands, a file does not come back', () async {
    await start();
    store.download(_en);
    await pumpEventQueue();
    source.arrive();
    store.deleteAll();
    await pumpEventQueue();
    expect(storage.files, isEmpty);
    expect(storage.parts, isEmpty);
    expect(source.reading, isEmpty);
  });

  test('what another tab fetched or deleted is noticed at a refresh', () async {
    final here = await start();
    final there = SpeechModelStore(
      storage: storage,
      source: source,
      policy: _atOnce,
    );
    addTearDown(there.dispose);
    await pumpEventQueue();
    there.download(_en);
    await arrive();
    expect(statusOf(_en), const SpeechModelStatus.absent());
    here.refresh();
    await pumpEventQueue();
    expect(statusOf(_en), const SpeechModelStatus.ready());

    there.deleteAll();
    await pumpEventQueue();
    here.refresh();
    await pumpEventQueue();
    expect(statusOf(_en), const SpeechModelStatus.absent());
    here.download(_en);
    await arrive();
    expect(statusOf(_en), const SpeechModelStatus.ready());
  });

  test('a refresh in the middle of it all changes nothing', () async {
    await start();
    store.download(_en);
    await pumpEventQueue();
    source.arrive();
    store.refresh();
    await pumpEventQueue();
    source.arrive();
    await pumpEventQueue();
    source.arrive(300);
    await pumpEventQueue();
    store
      ..delete(_en)
      ..refresh();
    await pumpEventQueue();
    expect(statusOf(_en), const SpeechModelStatus.absent());
    store
      ..download(_en)
      ..refresh();
    await arrive();
    expect(statusOf(_en), const SpeechModelStatus.ready());
  });

  test('choices are there after a restart', () async {
    await start();
    store
      ..choose(const [_uz, _en, _uz])
      ..pickVariant(const SpokenLanguage('uz-cyrl'));
    await pumpEventQueue();
    store.dispose();
    await start();
    expect(store.state.value.chosen, const [_uz, _en]);
    expect(
      store.state.value.entryOf(_uz)!.variant,
      const SpokenLanguage('uz-Cyrl'),
    );
  });

  test('what is here serves when the list does not come', () async {
    await start();
    store.download(_en);
    await arrive();
    store.dispose();
    source.files = null;
    await start();
    expect(store.state.value.listing, SpeechModelsListing.failed);
    expect(statusOf(_en), const SpeechModelStatus.ready());
    expect(
      await store.deliver(modelId: const SpeechModelId('shared')).last,
      isA<SpeechModelDelivery$Ready>(),
    );
    source.files = FakeSpeechModelSource.sample;
    store.refresh();
    await pumpEventQueue();
    expect(store.state.value.listing, SpeechModelsListing.listed);
    // And a list that was here stays.
    source.files = null;
    store.refresh();
    await pumpEventQueue();
    expect(store.state.value.listing, SpeechModelsListing.listed);
  });

  test('without an engine or a place to keep it there is no speech', () async {
    await start(engineVersion: () async => 0);
    expect(store.state.value.listing, SpeechModelsListing.unavailable);
    storage.isMissing = true;
    await start();
    expect(store.state.value.listing, SpeechModelsListing.unavailable);
    expect(
      await store.deliver(modelId: const SpeechModelId('own')).last,
      const SpeechModelDelivery.failed(SpeechDeliveryFailure.unavailable),
    );
  });

  test('an engine that did not open is asked again at the next look', () async {
    Exception? broken = Exception('no module');
    var asked = 0;
    await start(
      engineVersion: () async {
        asked++;
        if (broken case final reason?) throw reason;
        return 1;
      },
    );
    expect(store.state.value.listing, SpeechModelsListing.failed);
    expect(source.asked, 0);
    expect(errors, [broken]);

    broken = null;
    final listings = <SpeechModelsListing>[];
    store.state.addListener(() => listings.add(store.state.value.listing));
    await store.lookAgain();
    expect(listings.first, SpeechModelsListing.looking);
    expect(listings.last, SpeechModelsListing.listed);
    await store.lookAgain();
    expect(asked, 2);
  });

  test('what an older engine cannot read is not offered', () async {
    source.files = [
      ...source.files!,
      FakeSpeechModelSource.file('new', languages: const ['fr'], version: 9),
    ];
    await start(engineVersion: () async => 8);
    const fr = SpokenLanguage('fr');
    expect(store.state.value.modelOf(fr), isNull);
    expect(store.state.value.modelOf(_en), isNotNull);
  });

  test('made to wait, it looks at nothing before the first use', () async {
    store = SpeechModelStore(
      storage: storage,
      source: source,
      policy: _atOnce,
      looksAtOnce: false,
    );
    addTearDown(store.dispose);
    await pumpEventQueue();
    expect(source.asked, 0);
    final last = store.deliver(modelId: const SpeechModelId('own')).last;
    await arrive();
    expect(await last, isA<SpeechModelDelivery$Ready>());
  });

  test('disposed, it does nothing that is asked', () async {
    await start();
    store.download(_en);
    await arrive();
    final files = [...storage.files];
    store.dispose();
    source.reads.clear();
    final kept = (await storage.open()).choices;
    store
      ..download(_uz)
      ..pause(_en)
      ..choose(const [_en])
      ..pickVariant(const SpokenLanguage('uz-Cyrl'))
      ..delete(_en)
      ..deleteAll()
      ..refresh();
    await store.discard(storage.dataOf(SpeechFileHash(files.first)));
    await pumpEventQueue();
    expect(source.reads, isEmpty);
    expect(storage.files, files);
    expect((await storage.open()).choices, kept);
  });
}

/// [bytes] are the detector's; nothing else arrives.
final class _OneStream implements SpeechModelSource {
  const _OneStream(this.files, this.bytes);

  final List<SpeechModelFile> files;
  final Stream<List<int>> bytes;

  @override
  Future<List<SpeechModelFile>> models() async => files;

  @override
  Stream<List<int>> read(SpeechModelFile file, {int offset = 0}) =>
      file.kind == SpeechModelKind.detector
      ? bytes
      : StreamController<List<int>>().stream;
}

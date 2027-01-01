import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/mpx_speech.dart';
import 'package:mpx_speech/testing.dart';
import 'package:web/web.dart' as web;

void main() {
  var places = 0;
  String place() {
    final name = 'mpx-speech-test-${places++}';
    addTearDown(() => web.window.caches.delete(name).toDart);
    return name;
  }

  SpeechModelStorageContract.run(() {
    final name = place();
    return () => SpeechModelStorage(name);
  });

  final bytes = Uint8List.fromList(utf8.encode('model' * 1000));
  final file = SpeechModelFile.checked(
    id: const SpeechModelId('one'),
    kind: SpeechModelKind.detector,
    version: 1,
    size: bytes.length,
    sha256: sha256.convert(bytes).toString(),
  );

  test('another tab waits for the one that works on a file', () async {
    final name = place();
    final one = SpeechModelStorage(name);
    final other = SpeechModelStorage(name);
    await one.open();
    final order = <String>[];
    final release = Completer<void>();
    final first = one.alone(file.sha256, () async {
      order.add('one begins');
      await release.future;
      order.add('one ends');
    });
    final second = other.alone(
      file.sha256,
      () async => order.add('other begins'),
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    release.complete();
    await (first, second).wait;
    expect(order, ['one begins', 'one ends', 'other begins']);
  });

  test('work that fails says why, and lets the next one in', () async {
    final storage = SpeechModelStorage(place());
    await expectLater(
      storage.alone<void>(
        file.sha256,
        () async => throw const FakeSourceGone(),
      ),
      throwsA(isA<FakeSourceGone>()),
    );
    expect(await storage.alone(file.sha256, () async => 1), 1);
  });

  test('a file without a record goes at the next start', () async {
    final name = place();
    final cache = await web.window.caches.open(name).toDart;
    final address = 'https://mpx-speech.invalid/${file.sha256}/model';
    await cache.put(address.toJS, web.Response('x'.toJS)).toDart;
    final contents = await SpeechModelStorage(name).open();
    expect(contents.records, isEmpty);
    expect(await cache.match(address.toJS).toDart, isNull);
  });

  test('a store in the browser goes on after a restart', () async {
    final name = place();
    final source = FakeSpeechModelSource();
    Future<SpeechModelStore> start() async {
      final store = SpeechModelStore(
        storage: SpeechModelStorage(name),
        source: source,
      );
      while (store.state.value.listing == SpeechModelsListing.looking) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      return store;
    }

    Future<void> until(bool Function() isSo) async {
      while (!isSo()) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
    }

    const uz = SpokenLanguage('uz');
    final first = await start();
    first.download(uz);
    for (final id in ['detector', 'identifier']) {
      await until(() => source.reading.contains(id));
      source.arrive();
    }
    await until(() => source.reading.contains('own'));
    source.arrive(200);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    first
      ..pause(uz)
      ..dispose();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final second = await start();
    addTearDown(second.dispose);
    expect(
      second.state.value.modelOf(uz)!.status,
      const SpeechModelStatus.paused(SpeechDownload(received: 200, total: 500)),
    );
    second.download(uz);
    await until(() => source.reading.contains('own'));
    expect(source.reads.last, (id: 'own', offset: 200));
    source.arrive();
    await until(() => second.state.value.modelOf(uz)!.isReady);
  });

  test('a store in the browser does not fetch a broken file twice', () async {
    final source = FakeSpeechModelSource()..broken.add('detector');
    final store = SpeechModelStore(
      storage: SpeechModelStorage(place()),
      source: source,
    );
    addTearDown(store.dispose);
    Future<SpeechDeliveryFailure> failure() async =>
        (await store
                    .deliver(modelId: const SpeechModelId('own'), isAsked: true)
                    .last
                as SpeechModelDelivery$Failed)
            .reason;
    final first = failure();
    while (source.reading.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    source.arrive();
    expect(await first, SpeechDeliveryFailure.didNotArrive);
    expect(await failure(), SpeechDeliveryFailure.didNotArrive);
    expect(source.reads, hasLength(1));
  });
}

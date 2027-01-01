import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/mpx_speech.dart';

import '../support/model_server.dart';

void main() {
  late ModelServer server;
  setUp(() async => server = await ModelServer.start());
  tearDown(() => server.stop());

  final model = List.generate(300000, (i) => Random(i).nextInt(256));

  SpeechModelFile serve(String path, List<int> unpacked, SpeechModelKind kind) {
    final packed = gzip.encode(unpacked);
    server.files[path] = packed;
    return SpeechModelFile.checked(
      id: SpeechModelId(path),
      kind: kind,
      languages: [
        if (kind == SpeechModelKind.recogniser) const SpokenLanguage('en'),
      ],
      version: 1,
      size: packed.length,
      sha256: sha256.convert(packed).toString(),
      location: path,
    );
  }

  Future<List<int>> read(
    RepositoryModelSource source,
    SpeechModelFile file, {
    int offset = 0,
  }) => source.read(file, offset: offset).expand((bytes) => bytes).toList();

  test('reads a file whole and from an offset, over a redirect', () async {
    final file = serve('models/one.gz', model, SpeechModelKind.recogniser);
    final packed = server.files['models/one.gz']!;
    final source = RepositoryModelSource(files: [file], root: server.root);
    expect(await source.models(), [file]);
    expect(await read(source, file), packed);
    expect(await read(source, file, offset: 1000), packed.sublist(1000));
    expect(server.ranges, [null, 'bytes=1000-']);
  });

  test('skips what is here where ranges are not served', () async {
    final file = serve('models/one.gz', model, SpeechModelKind.recogniser);
    server.servesRanges = false;
    expect(
      await read(
        RepositoryModelSource(files: [file], root: server.root),
        file,
        offset: 70000,
      ),
      server.files['models/one.gz']!.sublist(70000),
    );
  });

  test('says nothing about who asks', () async {
    final file = serve('models/one.gz', model, SpeechModelKind.recogniser);
    await read(RepositoryModelSource(files: [file], root: server.root), file);
    expect(
      server.headers.single.keys,
      unorderedEquals(['user-agent', 'accept-encoding', 'host']),
    );
    expect(server.headers.single['user-agent']!.single, startsWith('Dart/'));
  });

  test('fails for an answer that is none', () async {
    final file = serve('models/one.gz', model, SpeechModelKind.recogniser);
    server.files.clear();
    await expectLater(
      read(RepositoryModelSource(files: [file], root: server.root), file),
      throwsA(isA<Exception>()),
    );
  });

  test('the pinned files have an address and a hash each', () {
    const files = PinnedSpeechModels.files;
    expect(files.map((file) => file.id).toSet(), hasLength(files.length));
    for (final file in files) {
      expect(SpeechModelFile.isSha256(file.sha256), isTrue, reason: file.id);
      expect(file.location, startsWith('models/'));
      expect(file.size, greaterThan(500000));
    }
    expect(
      files.map((file) => file.kind).toSet(),
      SpeechModelKind.values.toSet(),
    );
    expect(
      RepositoryModelSource().root.resolve(files.first.location).toString(),
      'https://huggingface.co/TelegramMessenger/TinyASR/resolve/'
      '${PinnedSpeechModels.revision}/models/tinylid.bin.gz',
    );
  });

  test('a store over a directory goes on after broken connections and a '
      'restart, and has the unpacked file in the end', () async {
    final directory = Directory.systemTemp.createTempSync('mpx_speech');
    addTearDown(() => directory.deleteSync(recursive: true));
    final files = [
      serve('models/vad.gz', [1, 2, 3], SpeechModelKind.detector),
      serve('models/one.gz', model, SpeechModelKind.recogniser),
    ];
    SpeechModelStore open(List<Duration> goesOnAfter) => SpeechModelStore(
      storage: SpeechModelStorage(directory.path),
      source: RepositoryModelSource(files: files, root: server.root),
      policy: SpeechFetchPolicy(goesOnAfter: goesOnAfter),
    );
    const en = SpokenLanguage('en');
    Future<SpeechModelsState> until(
      SpeechModelStore store,
      bool Function(SpeechModelsState state) test,
    ) async {
      while (!test(store.state.value)) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      return store.state.value;
    }

    bool isListed(SpeechModelsState state) =>
        state.listing == SpeechModelsListing.listed;

    server.breaksAfter = 100000;
    final isSmallOneHere = Completer<void>();
    server.waits['models/one.gz'] = isSmallOneHere.future;
    final first = open(const []);
    await until(first, isListed);
    first.download(en);
    // Two stores over one directory are not open at once in an app: the first
    // is to be done with the small file before it goes.
    final beside = SpeechModelStorage(directory.path);
    while (!await beside.holds(files.first.sha256)) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    isSmallOneHere.complete();
    await until(
      first,
      (state) =>
          state.modelOf(en)!.status ==
          const SpeechModelStatus.absent(hasFailed: true),
    );
    first.dispose();

    final second = open(const [Duration.zero]);
    addTearDown(second.dispose);
    final paused = await until(second, isListed);
    expect(paused.modelOf(en)!.status, isA<SpeechModelStatus$Paused>());
    server.asked.clear();
    second.download(en);
    await until(second, (state) => state.modelOf(en)!.isReady);

    // It never asked for what it had.
    final ranges = [
      for (final (path, range) in server.asked)
        if (path == 'models/one.gz') range,
    ];
    expect(ranges, hasLength(greaterThan(1)));
    expect(ranges, isNot(contains(null)));
    final ready =
        await second
                .deliver(modelId: const SpeechModelId('models/one.gz'))
                .first
            as SpeechModelDelivery$Ready;
    expect(File(ready.files.recogniser!.path!).readAsBytesSync(), model);
    expect(await ready.files.recogniser!.read(), model);
    expect(
      directory.listSync().where((file) => file.path.endsWith('.part')),
      isEmpty,
    );
  });
}

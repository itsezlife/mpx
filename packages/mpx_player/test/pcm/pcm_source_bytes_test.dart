import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/src/pcm/pcm_source_bytes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late HttpServer server;
  late IBytesStore store;
  late HttpBytesClient client;
  late RangedBytes ranged;
  late PcmSourceBytes bytes;
  late int asked;
  // Held back by a test that cancels.
  Completer<void>? gate;

  final file = Uint8List.fromList([
    for (var i = 0; i < 700 * 1024; i++) i * 7 % 251,
  ]);

  setUp(() async {
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    directory = Directory.systemTemp.createTempSync('mpx_pcm_source_');
    asked = 0;
    gate = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      asked++;
      final range = RegExp(
        r'bytes=(\d+)-(\d*)',
      ).firstMatch(request.headers.value(HttpHeaders.rangeHeader) ?? '')!;
      final start = int.parse(range[1]!);
      final last = range[2]!.isEmpty
          ? file.length - 1
          : int.parse(range[2]!).clamp(0, file.length - 1);
      await gate?.future;
      request.response
        ..statusCode = HttpStatus.partialContent
        ..headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$last/${file.length}',
        )
        ..contentLength = last - start + 1
        ..add(Uint8List.sublistView(file, start, last + 1));
      await request.response.close();
    });
    store = await BytesCache.open(
      directory: '${directory.path}/cache',
      throwOnOpenFailure: true,
    );
    client = HttpBytesClient();
    ranged = RangedBytes(store: store, client: client);
    bytes = PcmSourceBytes(ranged);
  });
  tearDown(() async {
    gate?.complete();
    await ranged.close();
    await client.close();
    await store.close();
    await server.close(force: true);
    directory.deleteSync(recursive: true);
  });

  PlayerSource source() => PlayerSource(
    RangedRequest(
      url: Uri.parse('http://127.0.0.1:${server.port}/voice'),
      cacheKey: const BytesCacheKey('voice'),
    ),
    mimeType: 'audio/ogg',
  );

  test('reads a file whole and keeps it', () async {
    expect(await bytes.read(source(), CancelToken()), file);
    final before = asked;
    expect(await bytes.read(source(), CancelToken()), file);
    expect(asked, before);
  });

  test('reads a file on the device where it is', () async {
    final path = '${directory.path}/take.ogg';
    File(path).writeAsBytesSync([1, 2, 3]);
    final local = PlayerSource.local(Uri.file(path), mimeType: 'audio/ogg');
    expect(await bytes.read(local, CancelToken()), [1, 2, 3]);
    expect(asked, 0);
  });

  test('ends once it is cancelled', () async {
    gate = Completer();
    final cancel = CancelToken();
    final read = bytes.read(source(), cancel);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    cancel.cancel();
    await expectLater(read, throwsA(anything));
  });

  test('tells how much is there while it reads', () async {
    const key = MediaKey.remote('voice');
    final scope = AssetCacheScope(
      producer: FakeAssetProducer(),
      clock: PlaybackClock(ticks: ManualPlaybackTickSource()),
      autoDownload: AutoDownloadPolicy.always,
    );
    addTearDown(scope.dispose);
    final shown = scope.attach(
      key,
      const AssetSpec(pixelWidth: 64, pixelHeight: 64),
      const AssetProfile(),
    );
    addTearDown(shown.detach);
    final told = <AssetTransfer>[];
    shown.addListener(() => told.add(shown.transfer));
    AssetOutsideReader? reader;
    bytes = PcmSourceBytes(
      ranged,
      watchSource: (request) => reader = scope.openOutsideReader(key),
    );
    await bytes.read(source(), CancelToken());

    expect(reader?.isClosed, isTrue);
    expect(
      told.whereType<AssetTransfer$Receiving>().map((it) => it.total),
      contains(file.length),
    );
    // All of it was there as the reader was closed.
    expect(shown.transfer, AssetTransfer.none);
  });
}

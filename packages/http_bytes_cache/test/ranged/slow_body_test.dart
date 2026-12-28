import 'dart:async';
import 'dart:io';

import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:test/test.dart';

import '../support/range_server.dart';

/// A body that comes a little at a time is there a little at a time, however
/// large the pieces a fast one is written in.
void main() {
  final body = patternBytes(20000);

  late HttpServer server;
  late Directory dir;
  late IBytesStore store;

  // A kilobyte every 50 ms.
  Future<void> trickle(HttpRequest request) async {
    final response = request.response
      ..bufferOutput = false
      ..statusCode = HttpStatus.partialContent
      ..headers.set('content-range', 'bytes 0-19999/20000')
      ..contentLength = body.length;
    for (var at = 0; at < body.length; at += 1000) {
      response.add(body.sublist(at, at + 1000));
      await response.flush();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    await response.close();
  }

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    unawaited(server.forEach(trickle));
    dir = Directory.systemTemp.createTempSync('slow_body_');
    store = await BytesCache.open(
      directory: dir.path,
      throwOnOpenFailure: true,
    );
  });

  tearDown(() async {
    await store.close();
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  });

  for (final (name, transfers) in [
    ('on this isolate', null),
    ("on the client's worker", const HttpBytesTransfers()),
  ]) {
    test('written $name', () async {
      final client = HttpBytesClient(transfers: transfers);
      addTearDown(client.close);
      final ranged = RangedBytes(store: store, client: client);
      addTearDown(ranged.close);
      final resource = await ranged.open(
        RangedRequest(
          url: Uri.parse('http://127.0.0.1:${server.port}/voice'),
          cacheKey: const BytesCacheKey('voice'),
        ),
      );
      var landings = 0;
      final events = resource.events.listen((event) {
        if (event is RangeLanded) landings++;
      });
      addTearDown(events.cancel);
      await resource.ensure(const ByteRange(0));
      expect(landings, inInclusiveRange(3, 8));
      expect(await resource.read(const ByteRange(0, 20000)), body);
    });
  }
}

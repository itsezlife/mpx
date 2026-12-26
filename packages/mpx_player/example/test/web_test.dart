/// Ogg/Opus voices in a page: on the browser's own element, and through the
/// real codec in its worker for a browser that has none. No package's own tests
/// have both.
///
/// Run with `CHROME_EXECUTABLE=$PWD/../tool/chrome.sh flutter test
/// --platform chrome test/web_test.dart`.
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_opus/mpx_opus.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:web/web.dart' as web;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const voice = MediaKey.remote('voice');
  const length = Duration(seconds: 3);

  final codec = LibopusCodec(
    web: LibopusWebFiles(
      worker: Uri(path: '/packages/mpx_opus/assets/mpx_opus_worker.js'),
      module: Uri(path: '/packages/mpx_opus/assets/mpx_opus.wasm'),
    ),
  );
  late final WebPlayerBackend backend;

  setUpAll(() async {
    final encoder = await codec.startEncoder(
      const OggOpusSettings(bitrate: 24000, tuning: OggOpusTuning.voice),
    );
    final file = BytesBuilder()
      ..add(
        await encoder.add(
          Float32List.fromList([
            // Too low to hear.
            for (var i = 0; i < OggOpusCodec.sampleRate * length.inSeconds; i++)
              math.sin(i * 2 * math.pi * 200 / OggOpusCodec.sampleRate) * .001,
          ]),
        ),
      )
      ..add(await encoder.finish());
    final url = web.URL.createObjectURL(
      web.Blob(
        [file.takeBytes().toJS].toJS,
        web.BlobPropertyBag(type: 'audio/ogg'),
      ),
    );
    backend = WebPlayerBackend.inBrowser(
      sourcesOf: (_) => [
        PlayerSource(
          RangedRequest(
            url: Uri.parse(url),
            cacheKey: const BytesCacheKey('voice'),
          ),
          mimeType: 'audio/ogg',
        ),
      ],
      bytes: _Page(),
      codec: codec,
    )!;
  });
  tearDownAll(() => backend.dispose());

  for (final (name, of) in [
    ('the browser itself', () => backend),
    ('the codec in its worker', () => backend.decoded),
  ]) {
    test('a voice plays to its end with $name', () async {
      final engine = of().create(voice, use: PlayerEngineUse.sound)
        ..prepare()
        ..play();
      addTearDown(engine.dispose);
      for (var i = 0; i < 300; i++) {
        if (engine.state.value.phase == PlayerPhase.ended) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      expect(engine.state.value.phase, PlayerPhase.ended);
      expect(engine.position.inMilliseconds, closeTo(3000, 30));
    });
  }
}

/// Reads what the page itself holds.
final class _Page implements IBytesResolver {
  @override
  Future<Uint8List> resolve(BytesRequest request) async {
    final answer = await web.window.fetch(request.url.toJS).toDart;
    return (await answer.arrayBuffer().toDart).toDart.asUint8List();
  }

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

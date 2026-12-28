import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:http_bytes_cache/native_reader.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_opus/mpx_opus.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/native.dart';

/// An Ogg/Opus file that is still on its way, on this device's real output:
/// played from what is there, waiting at a hole, sought into what is not there.
/// It is muted. Android has no PCM path, so there it runs nothing.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid) {
    test('a file on its way', () {}, skip: 'no PCM path on Android');
    return;
  }

  const song = MediaKey.remote('song');

  late Uint8List file;
  late _Origin origin;
  late Directory directory;
  late IBytesStore store;
  late HttpBytesClient client;
  late RangedBytes ranged;
  late NativeRangedReaders readers;
  late PolicySoundArbiter arbiter;
  late PcmPlayerBackend backend;

  // Forty seconds, over 200 KB: a file's opening reads its last 64 KB, and
  // there is to be a hole before those. Too quiet to be heard as well.
  setUpAll(() async {
    const second = OggOpusCodec.sampleRate;
    final encoder = await LibopusCodec().startEncoder(
      const OggOpusSettings(bitrate: 64000),
    );
    final random = Random(3);
    final bytes = BytesBuilder();
    for (var i = 0; i < 40; i++) {
      bytes.add(
        await encoder.add(
          Float32List.fromList([
            for (var i = 0; i < second; i++) random.nextDouble() * .002,
          ]),
        ),
      );
    }
    bytes.add(await encoder.finish());
    file = bytes.takeBytes();
    expect(file.length, greaterThan(200 * 1024));
  });

  setUp(() async {
    origin = await _Origin.start(file);
    directory = await Directory.systemTemp.createTemp('mpx_streamed_');
    store = await BytesCache.open(
      directory: directory.path,
      throwOnOpenFailure: true,
    );
    client = HttpBytesClient();
    ranged = RangedBytes(store: store, client: client, writeBytes: 2048);
    readers = NativeRangedReaders(ranged);
    arbiter = PolicySoundArbiter(
      policy: SoundPolicies.of(
        Platform.isIOS ? SoundPlatform.ios : SoundPlatform.desktop,
      ),
      hands: PlatformSoundHands.forPlatform()!,
    );
    backend = PcmPlayerBackend(
      files: LibopusCodec(),
      ranged: ranged,
      readers: readers,
      sourcesOf: (_) => [
        PlayerSource(
          RangedRequest(url: origin.url, cacheKey: const BytesCacheKey('song')),
          mimeType: 'audio/ogg',
        ),
      ],
      arbiter: arbiter,
    );
  });

  tearDown(() async {
    backend.dispose();
    await arbiter.dispose();
    await origin.close();
    await readers.close();
    await ranged.close();
    await client.close();
    await store.close();
    await directory.delete(recursive: true);
  });

  Future<void> until(PlayerEngine engine, bool Function() isSo) async {
    for (var i = 0; i < 200; i++) {
      if (isSo()) return;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    fail('never happened: ${engine.state.value} at ${engine.position}');
  }

  Future<PlayerEngine> ready() async {
    final engine = backend.create(song, use: PlayerEngineUse.sound)
      ..setVolume(0)
      ..prepare();
    addTearDown(engine.dispose);
    await until(engine, () => engine.state.value.phase == PlayerPhase.ready);
    return engine;
  }

  testWidgets('it plays what is there, waits at the hole and goes '
      'on', (_) async {
    origin
      ..let(0, file.length ~/ 10)
      ..let(file.length - 70000, file.length);
    final engine = await ready();
    expect(engine.state.value.duration!.inMilliseconds, closeTo(40000, 60));
    expect(engine.state.value.buffered, hasLength(greaterThan(1)));
    engine.play();
    await until(
      engine,
      () => engine.state.value.phase == PlayerPhase.buffering,
    );
    // The output still plays what it had taken.
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final at = engine.position;
    // A tenth of it, less the page that is not all there.
    expect(at.inMilliseconds, inInclusiveRange(2000, 4800));
    expect(engine.state.value.playing, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(engine.position, at);

    origin.let(0, file.length);
    await until(
      engine,
      () => engine.position > at + const Duration(milliseconds: 500),
    );
    expect(engine.state.value.phase, PlayerPhase.ready);
  });

  testWidgets('a seek into what is not there waits, and plays there once it '
      'came', (_) async {
    origin
      ..let(0, file.length ~/ 10)
      ..let(file.length - 70000, file.length);
    final engine = await ready();
    engine
      ..play()
      ..seekTo(const Duration(seconds: 20));
    await until(
      engine,
      () => engine.state.value.phase == PlayerPhase.buffering,
    );
    expect(engine.position, const Duration(seconds: 20));
    origin.let(file.length ~/ 4, file.length);
    await until(
      engine,
      () => engine.position > const Duration(milliseconds: 20500),
    );
    expect(engine.state.value.phase, PlayerPhase.ready);
  });
}

/// A server of one file that holds back each byte until it is let through.
final class _Origin {
  _Origin._(this._server, this._file);

  static Future<_Origin> start(Uint8List file) async {
    final origin = _Origin._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      file,
    );
    origin._server.listen(
      (request) => unawaited(origin._answer(request).catchError((Object _) {})),
    );
    return origin;
  }

  final HttpServer _server;
  final Uint8List _file;
  late final List<bool> _isLet = List.filled(_file.length, false);
  bool _isClosed = false;

  Uri get url => Uri.parse('http://127.0.0.1:${_server.port}/song');

  void let(int start, int end) => _isLet.fillRange(start, end, true);

  Future<void> _answer(HttpRequest request) async {
    final range = RegExp(
      r'bytes=(\d+)-(\d*)',
    ).firstMatch(request.headers.value(HttpHeaders.rangeHeader) ?? '')!;
    final start = int.parse(range[1]!);
    final end = range[2]!.isEmpty
        ? _file.length
        : min(int.parse(range[2]!) + 1, _file.length);
    final response = request.response
      ..bufferOutput = false
      ..statusCode = HttpStatus.partialContent
      ..headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-${end - 1}/${_file.length}',
      )
      ..contentLength = end - start;
    for (var at = start; at < end;) {
      while (!_isLet[at] && !_isClosed) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      if (_isClosed) return;
      final piece = min(at + 1024, end);
      response.add(Uint8List.sublistView(_file, at, piece));
      await response.flush();
      at = piece;
    }
    await response.close();
  }

  Future<void> close() async {
    _isClosed = true;
    await _server.close(force: true);
  }
}

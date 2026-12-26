import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:http_bytes_cache/native_reader.dart';

/// A server of one file that sends each byte only once a test lets it, in any
/// order, late or never, and the bytes cache in front of it.
final class ArrivingServer {
  ArrivingServer._(this._server, this._directory, this.file);

  static const int _piece = 4096;

  /// Starts one that serves [file], of which nothing is let through yet; it
  /// ends with the test.
  static Future<ArrivingServer> start(Uint8List file) async {
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    final server = ArrivingServer._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      Directory.systemTemp.createTempSync('mpx_pcm_stream_'),
      file,
    );
    server._server.listen(
      (request) => unawaited(server._answer(request).catchError((Object _) {})),
    );
    server._store = await BytesCache.open(
      directory: '${server._directory.path}/cache',
      throwOnOpenFailure: true,
    );
    server.ranged = RangedBytes(
      store: server._store,
      client: server._client,
      writeBytes: _piece,
    );
    server.readers = NativeRangedReaders(server.ranged);
    addTearDown(server._close);
    return server;
  }

  final HttpServer _server;
  final Directory _directory;
  late final IBytesStore _store;
  final HttpBytesClient _client = HttpBytesClient();
  late final RangedBytes ranged;
  late final NativeRangedReaders readers;

  /// What is served.
  final Uint8List file;

  late final List<bool> _isLet = List.filled(file.length, false);
  Completer<void> _more = Completer();
  bool _isClosed = false;

  /// Whether every answer breaks off where its next byte is not let through.
  bool _breaks = false;

  /// What the file is known by; another one is another file.
  String tag = '"one"';

  /// The first bytes asked for, in order.
  final List<int> asked = [];

  RangedRequest get source => RangedRequest(
    url: Uri.parse('http://127.0.0.1:${_server.port}/file'),
    cacheKey: const BytesCacheKey('file'),
  );

  /// Lets the bytes from [start] up to [end] through from now on.
  void let(int start, [int? end]) {
    _isLet.fillRange(start, math.min(end ?? file.length, file.length), true);
    _wake();
  }

  /// Breaks off whatever waits for a byte that is not let through, now and from
  /// now on, until [mend].
  void breakOff() {
    _breaks = true;
    _wake();
  }

  /// Answers as before [breakOff] again.
  void mend() => _breaks = false;

  void _wake() {
    final more = _more;
    _more = Completer();
    more.complete();
  }

  Future<void> _answer(HttpRequest request) async {
    final range = RegExp(
      r'bytes=(\d+)-(\d*)',
    ).firstMatch(request.headers.value(HttpHeaders.rangeHeader) ?? '')!;
    final start = int.parse(range[1]!);
    final end = range[2]!.isEmpty
        ? file.length
        : math.min(int.parse(range[2]!) + 1, file.length);
    asked.add(start);
    final response = request.response
      ..bufferOutput = false
      ..statusCode = HttpStatus.partialContent
      ..headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-${end - 1}/${file.length}',
      )
      ..headers.set(HttpHeaders.etagHeader, tag)
      ..contentLength = end - start;
    for (var at = start; at < end;) {
      while (!_isLet[at] && !_isClosed && !_breaks) {
        await _more.future;
      }
      if (_isClosed || !_isLet[at]) {
        // The connection ends with it.
        response.deadline = Duration.zero;
        return;
      }
      final piece = math.min(at + _piece, end);
      response.add(Uint8List.sublistView(file, at, piece));
      await response.flush();
      at = piece;
    }
    await response.close();
  }

  Future<void> _close() async {
    _isClosed = true;
    _wake();
    await readers.close();
    await ranged.close();
    await _client.close();
    await _store.close();
    await _server.close(force: true);
    _directory.deleteSync(recursive: true);
  }
}

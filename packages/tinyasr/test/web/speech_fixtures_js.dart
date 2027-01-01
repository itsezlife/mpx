import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tinyasr/tinyasr.dart';

import '../support/library_suite.dart';
import '../support/speech_files.dart';

@JS('fetch')
external JSPromise<_Response> _fetch(String url);

extension type _Response._(JSObject _) implements JSObject {
  external bool get ok;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

/// The fixtures in a page, from `files_server.dart`.
final class SpeechFixtures$JS implements SpeechFixtures {
  /// Creates the fixtures; the server starts at the first use.
  SpeechFixtures$JS();

  late final Future<({String address, bool hasModels})> _server = () async {
    final channel = spawnHybridUri(
      '/test/web/files_server.dart',
      stayAlive: true,
    );
    final answer = await channel.stream.first;
    final server = jsonDecode(answer! as String) as Map<String, Object?>;
    return (
      address: 'http://127.0.0.1:${server['port']}',
      hasModels: server['hasModels']! as bool,
    );
  }();

  @override
  Future<String?> get missing async => (await _server).hasModels
      ? null
      : 'no models: TINYASR_TEST_MODELS names no folder';

  /// The bytes at [path] of the server.
  Future<Uint8List> bytes(String path) async {
    final response = await _fetch('${(await _server).address}/$path').toDart;
    if (!response.ok) throw StateError('no $path');
    return (await response.arrayBuffer().toDart).toDart.asUint8List();
  }

  @override
  Future<TinyasrModelData> model(String name) async =>
      TinyasrModelData.bytes(await bytes('models/$name'));

  @override
  Future<Float32List> speech(SpeechFile speech) async =>
      SpeechFile.samplesOf(await bytes('files/${speech.fileName}'));
}

/// The package's files where the test runner serves them.
final TinyasrWebFiles testWebFiles = TinyasrWebFiles(
  module: Uri.parse('../packages/tinyasr/assets/tinyasr.wasm'),
  thread: Uri.parse('../packages/tinyasr/assets/tinyasr_thread.js'),
  worker: Uri.parse('../packages/tinyasr/assets/tinyasr_worker.js'),
);

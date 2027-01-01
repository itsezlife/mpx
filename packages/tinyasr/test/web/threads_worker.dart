import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:tinyasr/tinyasr.dart';

import '../support/speech_files.dart';

/// Runs in a worker of a page, which `web_threads_test.dart` serves, and posts
/// to it what came out: the library with threads, without them, and with a
/// module of another version.
Future<void> main() async {
  final result = <String, Object?>{};
  try {
    final library = await TinyasrLibrary.open(web: _files, webThreads: 3);
    result
      ..['version'] = library.version
      ..['oneThreadBecause'] = library.oneThreadBecause
      ..['stale'] = (await TinyasrLibrary.open(
        web: TinyasrWebFiles(
          module: _files.module,
          threads: Uri.parse('/stale.wasm'),
          thread: _files.thread,
        ),
        webThreads: 3,
      )).oneThreadBecause
      ..['noThread'] = (await TinyasrLibrary.open(
        web: TinyasrWebFiles(
          module: _files.module,
          threads: _files.threads,
          thread: Uri.parse('/nowhere.js'),
        ),
        webThreads: 3,
      )).oneThreadBecause;
    if (await _bytes('/models/en-ru-uk.tzf') case final recognizer?) {
      final models = library.loadModels(
        recognizer: TinyasrModelData.bytes(recognizer),
        voiceDetector: TinyasrModelData.bytes(
          (await _bytes('/models/silero_vad.onnx'))!,
        ),
      );
      final samples = SpeechFile.samplesOf(
        (await _bytes('/files/two_sentences.s16'))!,
      );
      for (final threads in [1, 2, 3]) {
        models.setThreads(threads);
        // The first run warms the compiler up.
        for (var run = 0; run < 3; run++) {
          final watch = Stopwatch()..start();
          result['text$threads'] = _hear(models, samples);
          result['ms$threads'] = watch.elapsedMilliseconds;
        }
      }
      models.close();
    }
    // The test of the worker gets whatever went wrong.
    // ignore: avoid_catches_without_on_clauses
  } catch (error, stack) {
    result['error'] = '$error\n$stack';
  }
  await _fetch(
    '/result',
    JSObject()
      ..['method'] = 'POST'.toJS
      ..['body'] = jsonEncode(result).toJS,
  ).toDart;
}

final TinyasrWebFiles _files = TinyasrWebFiles(
  module: Uri.parse('/assets/tinyasr.wasm'),
  threads: Uri.parse('/tinyasr-threads.wasm'),
  thread: Uri.parse('/assets/tinyasr_thread.js'),
);

String _hear(TinyasrModels models, Float32List samples) {
  final file = models.startFile(language: 'ru')
    ..push(samples)
    ..finish();
  final words = <TinyasrWord>[];
  for (var piece = file.next(); piece != null; piece = file.next()) {
    words.addAll(piece);
  }
  file.close();
  return TinyasrWord.textOf(words);
}

Future<Uint8List?> _bytes(String path) async {
  final response = await _fetch(path).toDart;
  if (!response.ok) return null;
  return (await response.arrayBuffer().toDart).toDart.asUint8List();
}

@JS('fetch')
external JSPromise<_Response> _fetch(String url, [JSObject? options]);

extension type _Response._(JSObject _) implements JSObject {
  external bool get ok;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

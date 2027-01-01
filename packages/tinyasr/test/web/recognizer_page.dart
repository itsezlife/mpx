import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:tinyasr/tinyasr.dart';

import '../support/speech_files.dart';

/// Runs in an isolated page itself, as an app does: a recogniser with threads,
/// its model from a `blob:` address, and how long the page was kept waiting.
Future<void> main() async {
  final result = <String, Object?>{};
  try {
    final recognizer = TinyasrRecognizer(
      threads: 3,
      web: TinyasrWebFiles(
        module: Uri.parse('assets/tinyasr.wasm'),
        threads: Uri.parse('tinyasr-threads.wasm'),
        thread: Uri.parse('assets/tinyasr_thread.js'),
        worker: Uri.parse('assets/tinyasr_worker.js'),
      ),
    );
    result['availability'] = '${await recognizer.availability()}';
    if (await _response('/models/en-ru-uk.tzf') case final recognizerFile?) {
      final samples = SpeechFile.samplesOf(
        (await (await _response(
          '/files/two_sentences.s16',
        ))!.arrayBuffer().toDart).toDart.asUint8List(),
      );
      final blob = _objectUrl(await recognizerFile.blob().toDart);
      final watch = Stopwatch()..start();
      var last = 0;
      var longest = 0;
      final timer = Timer.periodic(const Duration(milliseconds: 1), (_) {
        final now = watch.elapsedMilliseconds;
        if (now - last > longest) longest = now - last;
        last = now;
      });
      final models = await recognizer.loadModels(
        recognizer: TinyasrModelData.file(blob),
        voiceDetector: const TinyasrModelData.file('/models/silero_vad.onnx'),
      );
      result['loadMs'] = watch.elapsedMilliseconds;
      final started = watch.elapsedMilliseconds;
      final events = await models
          .startFile(
            language: 'ru',
            sound: Stream.fromIterable(List<Float32List>.filled(5, samples)),
          )
          .events
          .toList();
      result
        ..['fileMs'] = watch.elapsedMilliseconds - started
        ..['soundMs'] = samples.length * 5 / 16
        ..['longestGapMs'] = longest
        ..['text'] = TinyasrWord.textOf([
          for (final event in events)
            if (event case TinyasrCommitted(:final words)) ...words,
        ])
        ..['isDone'] = events.last is TinyasrDone;
      timer.cancel();
    }
    await recognizer.close();
    // The test of the page gets whatever went wrong.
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

Future<_Response?> _response(String path) async {
  final response = await _fetch(path).toDart;
  return response.ok ? response : null;
}

@JS('fetch')
external JSPromise<_Response> _fetch(String url, [JSObject? options]);

@JS('URL.createObjectURL')
external String _objectUrl(JSObject blob);

extension type _Response._(JSObject _) implements JSObject {
  external bool get ok;
  external JSPromise<JSArrayBuffer> arrayBuffer();
  external JSPromise<JSObject> blob();
}

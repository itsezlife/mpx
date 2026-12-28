import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';
import 'dart:ui_web' as ui_web;

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_opus/src/binding/opus_failure.dart';
import 'package:mpx_opus/src/libopus_web_files.dart';
import 'package:web/web.dart' as web;

/// The page's end of `mpx_opus_worker.js`: one worker for each place its files
/// come from, started at the first call and kept with the page, so a recording
/// does not wait for the library to load.
///
/// One that did not load or broke down is ended; what it had open fails, and
/// the next file gets a new one.
final class OpusWorker$JS {
  OpusWorker$JS._(LibopusWebFiles files)
    : _worker = web.Worker(_url(files.worker, _workerAsset).toString().toJS) {
    _worker
      ..addEventListener('message', _onMessage.toJS)
      ..addEventListener(
        'error',
        ((web.Event event) {
          // Without this the browser also reports it as the page's own.
          event.preventDefault();
          _end('the worker failed');
        }).toJS,
      );
    _post({'call': 'load', 'module': '${_url(files.module, _moduleAsset)}'});
  }

  /// The worker for [files], started when there is none.
  factory OpusWorker$JS.of(LibopusWebFiles files) {
    final running = _running[files];
    if (running != null && !running._hasEnded) return running;
    return _running[files] = OpusWorker$JS._(files);
  }

  static final Map<LibopusWebFiles, OpusWorker$JS> _running = {};

  static const String _workerAsset =
      'packages/mpx_opus/assets/mpx_opus_worker.js';
  static const String _moduleAsset = 'packages/mpx_opus/assets/mpx_opus.wasm';

  /// Whether this browser can run it.
  static bool get isSupported =>
      globalContext.has('Worker') &&
      globalContext.has('WebAssembly') &&
      // The library's 64-bit numbers.
      globalContext.has('BigInt64Array');

  /// The whole address: the worker's own is the base of a relative one there.
  static Uri _url(Uri? given, String asset) => Uri.parse(
    web.document.baseURI,
  ).resolveUri(given ?? Uri.parse(ui_web.assetManager.getAssetUrl(asset)));

  final web.Worker _worker;
  final Map<int, Completer<JSObject>> _asked = {};
  int _lastId = 0;
  bool _hasEnded = false;

  /// Asks for [call] with [arguments]: numbers, booleans, strings, sound,
  /// bytes and lists of bytes. Sound and bytes are copied now.
  Future<JSObject> ask(String call, Map<String, Object> arguments) {
    if (_hasEnded) {
      return Future.error(
        const OggOpusFailed(OggOpusFailed.codec, cause: 'the worker ended'),
        StackTrace.current,
      );
    }
    final id = ++_lastId;
    final answer = _asked[id] = Completer<JSObject>();
    _post({'id': id, 'call': call, ...arguments});
    return answer.future;
  }

  /// Asks for [call] and does not wait: for what nobody holds any more.
  void tell(String call, Map<String, Object> arguments) =>
      ask(call, arguments).ignore();

  void _post(Map<String, Object> message) {
    final object = JSObject();
    final moved = <JSAny>[];
    // A copy is handed over whole. A view would take all it is a view of.
    JSObject hand(JSObject list) {
      moved.add(list['buffer']!);
      return list;
    }

    for (final MapEntry(:key, :value) in message.entries) {
      object[key] = switch (value) {
        Float32List() => hand(Float32List.fromList(value).toJS),
        Uint8List() => hand(Uint8List.fromList(value).toJS),
        List<Uint8List>() => [
          for (final bytes in value) hand(Uint8List.fromList(bytes).toJS),
        ].toJS,
        _ => value.jsify(),
      };
    }
    _worker.postMessage(object, moved.toJS);
  }

  void _onMessage(web.MessageEvent event) {
    final answer = event.data! as JSObject;
    final id = (answer['id']! as JSNumber).toDartInt;
    if (answer['broken'] case final reason?) {
      return _end((reason as JSString).toDart);
    }
    final asked = _asked.remove(id);
    if (answer['error'] case final error?) {
      asked?.completeError(
        OpusFailure.of((error as JSNumber).toDartInt),
        StackTrace.current,
      );
    } else {
      asked?.complete(answer);
    }
  }

  void _end(String reason) {
    if (_hasEnded) return;
    _hasEnded = true;
    _worker.terminate();
    final asked = _asked.values.toList();
    _asked.clear();
    for (final answer in asked) {
      answer.completeError(
        OggOpusFailed(OggOpusFailed.codec, cause: reason),
        StackTrace.current,
      );
    }
  }
}

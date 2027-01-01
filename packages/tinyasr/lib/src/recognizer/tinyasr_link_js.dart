import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:tinyasr/src/library/tinyasr_library.dart';
import 'package:tinyasr/src/library/tinyasr_model_data.dart';
import 'package:tinyasr/src/recognizer/tinyasr_engine.dart';
import 'package:tinyasr/src/recognizer/tinyasr_link.dart';
import 'package:tinyasr/src/recognizer/tinyasr_message.dart';
import 'package:tinyasr/src/web/tinyasr_web_files.dart';
import 'package:tinyasr/src/web/tinyasr_web_module.dart';

/// Starts a worker with an engine.
Future<TinyasrLink> $startLink({
  required int threads,
  required Set<int> cores,
  required TinyasrWebFiles web,
}) async => TinyasrLink$JS(threads: threads, web: web);

@JS('Worker')
extension type _Worker._(JSObject _) implements JSObject {
  external factory _Worker(String url);
  external set onmessage(JSFunction handler);
  external set onerror(JSFunction handler);
  external void postMessage(JSAny? message, JSArray<JSAny> transfer);
  external void terminate();
}

@JS('postMessage')
external void _postMessage(JSAny? message);

@JS('onmessage')
external set _onmessage(JSFunction handler);

@JS('MessageChannel')
extension type _MessageChannel._(JSObject _) implements JSObject {
  external factory _MessageChannel();
  external _MessagePort get port1;
  external _MessagePort get port2;
}

extension type _MessagePort._(JSObject _) implements JSObject {
  external set onmessage(JSFunction? handler);
  external void postMessage(JSAny? message);
}

/// What a message of [TinyasrWire] is to a browser.
abstract final class _WireJS {
  static JSArray<JSAny?> of(TinyasrWire wire, List<JSAny> transfer) => [
    for (final part in wire)
      switch (part) {
        // A copy of its own is handed over whole; a view would take all it is
        // a view of.
        Float32List() => _hand(Float32List.fromList(part).toJS, transfer),
        Uint8List() => _hand(Uint8List.fromList(part).toJS, transfer),
        List<Object?>() => of(part, transfer),
        _ => part.jsify(),
      },
  ].toJS;

  static JSObject _hand(JSObject list, List<JSAny> transfer) {
    transfer.add(list['buffer']!);
    return list;
  }

  static TinyasrWire read(JSAny? message) => [
    for (final part in (message! as JSArray<JSAny?>).toDart) _part(part),
  ];

  static Object? _part(JSAny? part) {
    if (part == null) return null;
    if (part.isA<JSArray>()) return read(part);
    if (part.isA<JSFloat32Array>()) return (part as JSFloat32Array).toDart;
    if (part.isA<JSUint8Array>()) return (part as JSUint8Array).toDart;
    final value = part.dartify();
    // A page has one kind of number; where Dart has two, a whole one is meant
    // as such.
    return value is double && value == value.truncateToDouble()
        ? value.toInt()
        : value;
  }
}

/// The way into a worker, `tinyasr_worker.js`.
final class TinyasrLink$JS implements TinyasrLink {
  /// Starts the worker.
  TinyasrLink$JS({required int threads, required TinyasrWebFiles web})
    : _worker = _Worker('${TinyasrWebModule.worker(web)}') {
    // The worker has another base for an address.
    _worker.postMessage(
      _WireJS.of([
        threads,
        '${TinyasrWebModule.oneThread(web)}',
        '${TinyasrWebModule.threads(web)}',
        '${TinyasrWebModule.thread(web)}',
      ], []),
      <JSAny>[].toJS,
    );
  }

  final _Worker _worker;

  @override
  void listen({
    required void Function(TinyasrReply reply) onReply,
    required void Function(String reason) onLost,
  }) {
    var isLost = false;
    _worker
      ..onmessage = ((JSObject event) {
        onReply(TinyasrReply.of(_WireJS.read(event['data'])));
      }).toJS
      ..onerror = ((JSObject event) {
        // Without this the browser also reports it as the page's own.
        event.callMethod<JSAny?>('preventDefault'.toJS);
        if (isLost) return;
        isLost = true;
        final reason = event['message'] as JSString?;
        _worker.terminate();
        onLost('the worker failed: ${reason?.toDart ?? 'it did not load'}');
      }).toJS;
  }

  @override
  void send(TinyasrRequest request) {
    final transfer = <JSAny>[];
    final message = _WireJS.of(request.wire, transfer);
    _worker.postMessage(message, transfer.toJS);
  }

  @override
  TinyasrModelData ship(TinyasrModelData model) => model;

  @override
  Future<void> end() async => _worker.terminate();
}

/// The worker's own side, for `tool/web_worker.dart`.
abstract final class TinyasrWorker$JS {
  /// Waits for the first message, which says how to open the library, and
  /// serves the rest.
  static void run() {
    TinyasrEngine? running;
    final channel = _MessageChannel();
    Completer<void>? resting;
    channel.port1.onmessage = ((JSAny? _) {
      final rested = resting;
      resting = null;
      rested?.complete();
    }).toJS;
    _onmessage = ((JSObject event) {
      final wire = _WireJS.read(event['data']);
      if (running case final engine?) {
        return engine.receive(TinyasrRequest.of(wire));
      }
      final [
        threads as int,
        module as String,
        threadsModule as String,
        thread as String,
      ] = wire;
      running = TinyasrEngine(
        open: () => TinyasrLibrary.open(
          web: TinyasrWebFiles(
            module: Uri.parse(module),
            threads: Uri.parse(threadsModule),
            thread: Uri.parse(thread),
          ),
          webThreads: threads,
        ),
        tell: (reply) => _postMessage(_WireJS.of(reply.wire, [])),
        // A browser makes timers in a row wait for 4 ms each; a message to
        // itself it does not.
        rest: () {
          final rest = resting = Completer();
          channel.port2.postMessage(null);
          return rest.future;
        },
        threads: threads,
        cores: const {},
      );
    }).toJS;
  }
}

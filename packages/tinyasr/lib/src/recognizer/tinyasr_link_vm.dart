import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:tinyasr/src/library/tinyasr_library.dart';
import 'package:tinyasr/src/library/tinyasr_model_data.dart';
import 'package:tinyasr/src/recognizer/tinyasr_engine.dart';
import 'package:tinyasr/src/recognizer/tinyasr_link.dart';
import 'package:tinyasr/src/recognizer/tinyasr_message.dart';
import 'package:tinyasr/src/web/tinyasr_web_files.dart';

/// Starts an isolate with an engine.
Future<TinyasrLink> $startLink({
  required int threads,
  required Set<int> cores,
  required TinyasrWebFiles web,
}) => TinyasrLink$VM.start(threads: threads, cores: cores);

typedef _Start = ({SendPort replies, int threads, Set<int> cores});

/// The way into an isolate.
final class TinyasrLink$VM implements TinyasrLink {
  TinyasrLink$VM._(this._isolate, this._replies, this._ended);

  /// Starts the isolate.
  static Future<TinyasrLink$VM> start({
    required int threads,
    required Set<int> cores,
  }) async {
    final replies = ReceivePort();
    final ended = ReceivePort();
    final isolate = await Isolate.spawn(
      _run,
      (replies: replies.sendPort, threads: threads, cores: cores),
      onExit: ended.sendPort,
      onError: ended.sendPort,
      debugName: 'tinyasr',
    );
    return TinyasrLink$VM._(isolate, replies, ended);
  }

  final Isolate _isolate;
  final ReceivePort _replies;
  final ReceivePort _ended;
  final Completer<void> _hasEnded = Completer();
  final Completer<SendPort> _requests = Completer();
  SendPort? _port;
  bool _isEnding = false;

  @override
  void listen({
    required void Function(TinyasrReply reply) onReply,
    required void Function(String reason) onLost,
  }) {
    _replies.listen((message) {
      if (message is SendPort) {
        _port = message;
        return _requests.complete(message);
      }
      onReply(TinyasrReply.of(message as TinyasrWire));
    });
    _ended.listen((message) {
      if (_hasEnded.isCompleted) return;
      _hasEnded.complete();
      _replies.close();
      _ended.close();
      if (_isEnding) return;
      // An error comes as its text and its stack, an end as null.
      onLost(switch (message) {
        [final error, ...] => '$error',
        _ => 'the isolate ended',
      });
    });
  }

  @override
  void send(TinyasrRequest request) {
    final wire = [
      for (final part in request.wire)
        part is TypedData ? TransferableTypedData.fromList([part]) : part,
    ];
    // In order all the same: every request before the port waits for it.
    if (_port case final port?) return port.send(wire);
    unawaited(_requests.future.then((port) => port.send(wire)));
  }

  /// Native memory is the same in every isolate, so the bytes go straight
  /// where the library will read them.
  @override
  TinyasrModelData ship(TinyasrModelData model) {
    if (model is! TinyasrModelBytes) return model;
    final bytes = model.bytes;
    final memory = malloc<Uint8>(math.max(bytes.length, 1));
    memory.asTypedList(bytes.length).setAll(0, bytes);
    return TinyasrModelMemory(memory.address, bytes.length);
  }

  @override
  Future<void> end() {
    _isEnding = true;
    _isolate.kill();
    return _hasEnded.future;
  }

  static void _run(_Start start) {
    final requests = ReceivePort();
    final engine = TinyasrEngine(
      open: TinyasrLibrary.open,
      tell: (reply) => start.replies.send(reply.wire),
      // A timer stands in line behind the messages that came before it.
      rest: () => Future.delayed(Duration.zero),
      threads: start.threads,
      cores: start.cores,
    );
    requests.listen((message) {
      final wire = (message as TinyasrWire)
          .map(
            (part) => part is TransferableTypedData
                ? part.materialize().asFloat32List()
                : part,
          )
          .toList();
      engine.receive(TinyasrRequest.of(wire));
    });
    start.replies.send(requests.sendPort);
  }
}

import 'package:tinyasr/src/library/tinyasr_model_data.dart';
import 'package:tinyasr/src/recognizer/tinyasr_message.dart';

/// The way from a recogniser to its engine: an isolate, a worker, or neither
/// in a test.
abstract interface class TinyasrLink {
  /// Listens to the engine: [onReply] to what it tells, [onLost] once if it is
  /// gone without having been closed.
  void listen({
    required void Function(TinyasrReply reply) onReply,
    required void Function(String reason) onLost,
  });

  /// Sends [request].
  void send(TinyasrRequest request);

  /// [model] as it is best sent: bytes may go into the library's memory here,
  /// so that they are copied once.
  TinyasrModelData ship(TinyasrModelData model);

  /// Ends the isolate or the worker, after the engine's last answer.
  Future<void> end();
}

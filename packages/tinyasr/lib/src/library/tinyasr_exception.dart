/// What a [TinyasrException] is about.
enum TinyasrFault {
  /// There is no library, or this platform or browser cannot run it.
  library,

  /// The recognizer's model file.
  recognizer,

  /// The voice detector's model file.
  voiceDetector,

  /// The paragraph model's file.
  paragraphs,

  /// The language identifier's model file.
  identifier,

  /// The language asked for: the model does not have it, or it was none or
  /// several.
  language,

  /// The sound of a recording: its stream failed, or a sample is no number.
  sound,

  /// There was not enough memory.
  memory,

  /// The library broke down and answers no more. A native one ends the process
  /// instead; this is how a browser's ends, or a recogniser that lost its
  /// isolate.
  crashed,
}

/// The library refused or could not go on.
///
/// A mistake in the calling code (something closed, a number out of range) is
/// an [Error] instead.
final class TinyasrException implements Exception {
  /// Creates a failure of [fault] with the library's own [message].
  const TinyasrException(this.fault, this.message);

  /// The failure a load told of by [message]: the library reads two files in
  /// one call and names the one it refuses in the text alone.
  factory TinyasrException.ofLoad(String message) => TinyasrException(
    _voiceDetector.any(message.startsWith)
        ? TinyasrFault.voiceDetector
        : TinyasrFault.recognizer,
    message,
  );

  static const _voiceDetector = [
    'no VAD model',
    'vad file:',
    'not an ONNX model',
    'ONNX model:',
    'silero_vad.onnx:',
  ];

  /// What it is about: for a model's file, the file to replace.
  final TinyasrFault fault;

  /// The reason, for a log.
  final String message;

  @override
  String toString() => 'TinyasrException(${fault.name}: $message)';
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:tinyasr/src/library/tinyasr_exception.dart';
import 'package:tinyasr/src/library/tinyasr_model_data.dart';

/// What the classes of `src/library` ask of the library, and the one thing
/// that differs between a native library and a WebAssembly module: memory by
/// its address, and the C functions by the headers' names.
///
/// Nothing is checked on this side. Everything above is written once, so a
/// lifetime or a length is checked once.
abstract base class TinyasrBinding {
  /// For the two platforms and the tests' own.
  TinyasrBinding();

  /// Why there is one thread whatever is set, or null.
  String? get oneThreadBecause;

  // --- Memory --------------------------------------------------------------

  /// An address of [size] bytes, aligned for samples; never null. Throws a
  /// [TinyasrException] when there is no memory.
  int allocate(int size);

  /// Gives back what [allocate] gave for the same [size].
  void release(int address, int size);

  /// Copies [bytes] to [address].
  void write(int address, Uint8List bytes);

  /// A copy of [length] bytes at [address].
  Uint8List read(int address, int length);

  /// The text at [address] up to its zero byte, or null for a null address.
  String? text(int address);

  /// The file at [path], in memory the caller releases. Throws a
  /// [TinyasrException] of [fault] where there are no files or not this one.
  ({int address, int size}) readFile(String path, TinyasrFault fault);

  /// Whether the library opens files by itself.
  bool get opensFiles;

  /// [model] in a form a load can take at once. In a page a file is an address
  /// to read from, which takes its time. Throws a [TinyasrException] of
  /// [fault].
  Future<TinyasrModelData> fetch(
    TinyasrModelData model,
    TinyasrFault fault,
  ) async => model;

  // --- With memory for the length of a call ---------------------------------

  /// Runs [body] with [size] bytes of memory.
  T using<T>(int size, T Function(int address) body) {
    // One byte more than nothing, so that the address is never null: the
    // library takes a null one for an argument that is missing.
    final taken = size == 0 ? 1 : size;
    final address = allocate(taken);
    try {
      return body(address);
    } finally {
      release(address, taken);
    }
  }

  /// Runs [body] with a copy of [samples].
  T usingSamples<T>(Float32List samples, T Function(int address) body) =>
      using(samples.length * 4, (address) {
        write(
          address,
          samples.buffer.asUint8List(
            samples.offsetInBytes,
            samples.lengthInBytes,
          ),
        );
        return body(address);
      });

  /// Runs [body] with [text] as the library reads one, null for none.
  T usingText<T>(String? text, T Function(int address) body) {
    if (text == null) return body(0);
    final bytes = utf8.encode(text);
    return using(bytes.length + 1, (address) {
      write(address, Uint8List(bytes.length + 1)..setAll(0, bytes));
      return body(address);
    });
  }

  /// A copy of [count] samples at [address].
  Float32List samples(int address, int count) =>
      read(address, count * 4).buffer.asFloat32List(0, count);

  // --- tinyasr.h -------------------------------------------------------------
  // The names and the order of the arguments are the headers'; an address
  // stands for each pointer.

  /// See the header.
  int version();

  /// See the header.
  int load(int asr, int asrSize, int vad, int vadSize, int error, int size);

  /// See the header.
  int loadFile(int asrPath, int vadPath, int error, int size);

  /// See the header.
  int setPara(int models, int para, int paraSize, int error, int size);

  /// See the header.
  int setParaFile(int models, int path, int error, int size);

  /// See the header.
  void free(int models);

  /// See the header.
  int chunkMs(int models);

  /// See the header.
  int langCount(int models);

  /// See the header.
  int lang(int models, int index);

  /// See the header.
  void setThreads(int models, int threads);

  /// See the header. [clock] is called only from inside the calls of this
  /// session.
  int sessionNew(
    int models,
    int lang,
    double Function()? clock,
    int beam,
    int lowCpu,
    int error,
    int size,
  );

  /// See the header.
  int sessionPush(int session, int samples, int count);

  /// See the header.
  int sessionFinish(int session);

  /// See the header.
  int sessionLang(int session);

  /// See the header.
  void sessionSetContext(
    int session,
    int title,
    int description,
    int caption,
    double score,
  );

  /// See the header.
  void sessionFree(int session);

  /// See the header.
  int fileNew(int models, int lang, int beam, int error, int size);

  /// See the header.
  void fileSetContext(
    int file,
    int title,
    int description,
    int caption,
    double score,
  );

  /// See the header.
  void filePush(int file, int samples, int count);

  /// See the header.
  void fileFinish(int file);

  /// See the header.
  int fileLang(int file);

  /// See the header.
  int fileNext(int file);

  /// See the header.
  double fileProgress(int file);

  /// See the header.
  double filePosition(int file);

  /// See the header.
  void fileFree(int file);

  // --- tinylid.h -------------------------------------------------------------

  /// See the header.
  int lidLoad(int model, int size);

  /// See the header.
  void lidFree(int model);

  /// See the header.
  int lidLanguageCount(int model);

  /// See the header.
  int lidLanguage(int model, int index);

  /// See the header: `tinylid_predict`, or `tinylid_predict_parallel`.
  int lidPredict(
    int model,
    int samples,
    int count,
    int sampleRate,
    int exact,
    int out, {
    required bool parallel,
  });

  /// See the header.
  void lidSetThreads(int model, int threads);

  /// See the header.
  int lidDetect(
    int model,
    int samples,
    int count,
    int candidates,
    int language,
    int languageSize,
    int probability,
  );

  /// See the header.
  int lidRestrict(int model, int probabilities, int languages, int out);

  /// See the header.
  int lidSetVad(int model, int vad, int size);

  /// See the header.
  int lidSpeech(int model, int samples, int count, int out);

  /// See the header.
  int lidLogMel(int model, int samples, int count, int sampleRate, int out);
}

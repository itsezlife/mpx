import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:tinyasr/src/binding/tinyasr_binding.dart';
import 'package:tinyasr/src/binding/tinyasr_symbols.dart';
import 'package:tinyasr/src/library/tinyasr_availability.dart';
import 'package:tinyasr/src/library/tinyasr_exception.dart';
import 'package:tinyasr/src/web/tinyasr_web_files.dart';

/// Asks the library for its version, the one call that needs nothing.
TinyasrAvailability get $libraryAvailability {
  try {
    return TinyasrAvailable(version: tinyasr_version());
    // A library or a symbol that is not there surfaces as exactly this Error:
    // it is the answer asked for, not a bug to pass on.
    // ignore: avoid_catching_errors
  } on ArgumentError catch (error) {
    return TinyasrUnavailable('the native library is not in the app: $error');
  }
}

/// The library the app was built with; it was loaded with the app.
Future<TinyasrBinding> $openLibrary({
  required TinyasrWebFiles web,
  required int threads,
}) async => switch ($libraryAvailability) {
  TinyasrAvailable() => TinyasrBinding$VM(),
  TinyasrUnavailable(:final reason) => throw TinyasrException(
    TinyasrFault.library,
    reason,
  ),
};

/// The native library.
///
/// It holds nothing but the clocks of its sessions: addresses mean the same in
/// every isolate, so memory filled in one may be used in another.
final class TinyasrBinding$VM extends TinyasrBinding {
  final Map<int, NativeCallable<Double Function()>> _clocks = {};

  @override
  String? get oneThreadBecause => null;

  // --- Memory --------------------------------------------------------------

  Pointer<Uint8> _at(int address) => Pointer.fromAddress(address);
  Pointer<Void> _object(int address) => Pointer.fromAddress(address);
  Pointer<Float> _samplesAt(int address) => Pointer.fromAddress(address);

  @override
  int allocate(int size) {
    try {
      return malloc<Uint8>(size).address;
      // How `malloc` tells of no memory.
      // ignore: avoid_catching_errors
    } on ArgumentError {
      throw TinyasrException(TinyasrFault.memory, 'no memory for $size bytes');
    }
  }

  @override
  void release(int address, int size) => malloc.free(_at(address));

  @override
  void write(int address, Uint8List bytes) =>
      _at(address).asTypedList(bytes.length).setAll(0, bytes);

  @override
  Uint8List read(int address, int length) =>
      Uint8List.fromList(_at(address).asTypedList(length));

  @override
  String? text(int address) {
    if (address == 0) return null;
    final bytes = _at(address);
    var length = 0;
    while (bytes[length] != 0) {
      length++;
    }
    return utf8.decode(bytes.asTypedList(length));
  }

  @override
  bool get opensFiles => true;

  @override
  ({int address, int size}) readFile(String path, TinyasrFault fault) {
    final RandomAccessFile file;
    try {
      file = File(path).openSync();
    } on FileSystemException catch (error) {
      throw TinyasrException(fault, 'cannot open the file: $error');
    }
    try {
      final size = file.lengthSync();
      // malloc may give no address for no bytes.
      final address = allocate(math.max(size, 1));
      final bytes = _at(address).asTypedList(size);
      var read = 0;
      while (read < size) {
        final count = file.readIntoSync(bytes, read);
        if (count == 0) break;
        read += count;
      }
      return (address: address, size: read);
    } on FileSystemException catch (error) {
      throw TinyasrException(fault, 'cannot read the file: $error');
    } finally {
      file.closeSync();
    }
  }

  // --- tinyasr.h -------------------------------------------------------------

  @override
  int version() => tinyasr_version();

  @override
  int load(int asr, int asrSize, int vad, int vadSize, int error, int size) =>
      tinyasr_load(
        _at(asr),
        asrSize,
        _at(vad),
        vadSize,
        _at(error),
        size,
      ).address;

  @override
  int loadFile(int asrPath, int vadPath, int error, int size) =>
      tinyasr_load_file(_at(asrPath), _at(vadPath), _at(error), size).address;

  @override
  int setPara(int models, int para, int paraSize, int error, int size) =>
      tinyasr_set_para(_object(models), _at(para), paraSize, _at(error), size);

  @override
  int setParaFile(int models, int path, int error, int size) =>
      tinyasr_set_para_file(_object(models), _at(path), _at(error), size);

  @override
  void free(int models) => tinyasr_free(_object(models));

  @override
  int chunkMs(int models) => tinyasr_chunk_ms(_object(models));

  @override
  int langCount(int models) => tinyasr_lang_count(_object(models));

  @override
  int lang(int models, int index) =>
      tinyasr_lang(_object(models), index).address;

  @override
  void setThreads(int models, int threads) =>
      tinyasr_set_threads(_object(models), threads);

  @override
  int sessionNew(
    int models,
    int lang,
    double Function()? clock,
    int beam,
    int lowCpu,
    int error,
    int size,
  ) {
    // The library asks the time on the thread that called it, so the closure
    // runs in the isolate it came from.
    final callable = clock == null
        ? null
        : (NativeCallable<Double Function()>.isolateLocal(
            clock,
            exceptionalReturn: 0.0,
          )..keepIsolateAlive = false);
    final session = tinyasr_session_new(
      _object(models),
      _at(lang),
      callable?.nativeFunction ?? nullptr,
      beam,
      lowCpu,
      _at(error),
      size,
    ).address;
    if (callable == null) return session;
    if (session == 0) {
      callable.close();
    } else {
      _clocks[session] = callable;
    }
    return session;
  }

  @override
  int sessionPush(int session, int samples, int count) => tinyasr_session_push(
    _object(session),
    _samplesAt(samples),
    count,
  ).address;

  @override
  int sessionFinish(int session) =>
      tinyasr_session_finish(_object(session)).address;

  @override
  int sessionLang(int session) =>
      tinyasr_session_lang(_object(session)).address;

  @override
  void sessionSetContext(
    int session,
    int title,
    int description,
    int caption,
    double score,
  ) => tinyasr_session_set_context(
    _object(session),
    _at(title),
    _at(description),
    _at(caption),
    score,
  );

  @override
  void sessionFree(int session) {
    tinyasr_session_free(_object(session));
    _clocks.remove(session)?.close();
  }

  @override
  int fileNew(int models, int lang, int beam, int error, int size) =>
      tinyasr_file_new(
        _object(models),
        _at(lang),
        beam,
        _at(error),
        size,
      ).address;

  @override
  void fileSetContext(
    int file,
    int title,
    int description,
    int caption,
    double score,
  ) => tinyasr_file_set_context(
    _object(file),
    _at(title),
    _at(description),
    _at(caption),
    score,
  );

  @override
  void filePush(int file, int samples, int count) =>
      tinyasr_file_push(_object(file), _samplesAt(samples), count);

  @override
  void fileFinish(int file) => tinyasr_file_finish(_object(file));

  @override
  int fileLang(int file) => tinyasr_file_lang(_object(file)).address;

  @override
  int fileNext(int file) => tinyasr_file_next(_object(file)).address;

  @override
  double fileProgress(int file) => tinyasr_file_progress(_object(file));

  @override
  double filePosition(int file) => tinyasr_file_position(_object(file));

  @override
  void fileFree(int file) => tinyasr_file_free(_object(file));

  // --- tinylid.h -------------------------------------------------------------

  @override
  int lidLoad(int model, int size) => tinylid_load(_at(model), size).address;

  @override
  void lidFree(int model) => tinylid_free(_object(model));

  @override
  int lidLanguageCount(int model) => tinylid_num_languages(_object(model));

  @override
  int lidLanguage(int model, int index) =>
      tinylid_language(_object(model), index).address;

  @override
  int lidPredict(
    int model,
    int samples,
    int count,
    int sampleRate,
    int exact,
    int out, {
    required bool parallel,
  }) => (parallel ? tinylid_predict_parallel : tinylid_predict)(
    _object(model),
    _samplesAt(samples),
    count,
    sampleRate,
    exact,
    _samplesAt(out),
  );

  @override
  void lidSetThreads(int model, int threads) =>
      tinylid_set_threads(_object(model), threads);

  @override
  int lidDetect(
    int model,
    int samples,
    int count,
    int candidates,
    int language,
    int languageSize,
    int probability,
  ) => tinylid_detect(
    _object(model),
    _samplesAt(samples),
    count,
    _at(candidates),
    _at(language),
    languageSize,
    _samplesAt(probability),
  );

  @override
  int lidRestrict(int model, int probabilities, int languages, int out) =>
      tinylid_restrict(
        _object(model),
        _samplesAt(probabilities),
        _at(languages),
        _samplesAt(out),
      );

  @override
  int lidSetVad(int model, int vad, int size) =>
      tinylid_set_vad(_object(model), _at(vad), size);

  @override
  int lidSpeech(int model, int samples, int count, int out) => tinylid_speech(
    _object(model),
    _samplesAt(samples),
    count,
    _samplesAt(out),
  );

  @override
  int lidLogMel(int model, int samples, int count, int sampleRate, int out) =>
      tinylid_log_mel(
        _object(model),
        _samplesAt(samples),
        count,
        sampleRate,
        _samplesAt(out),
      );
}

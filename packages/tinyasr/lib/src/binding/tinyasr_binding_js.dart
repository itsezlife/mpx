import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:tinyasr/src/binding/tinyasr_binding.dart';
import 'package:tinyasr/src/library/tinyasr_availability.dart';
import 'package:tinyasr/src/library/tinyasr_exception.dart';
import 'package:tinyasr/src/library/tinyasr_model_data.dart';
import 'package:tinyasr/src/web/tinyasr_web_build.dart';
import 'package:tinyasr/src/web/tinyasr_web_files.dart';
import 'package:tinyasr/src/web/tinyasr_web_module.dart';
import 'package:tinyasr/src/web/tinyasr_web_threads.dart';

/// Whether this browser can run the module. That it can be fetched is not
/// known before it is.
TinyasrAvailability get $libraryAvailability =>
    switch (TinyasrWebModule.unsupported) {
      null => TinyasrAvailable(
        version: TinyasrWebBuild.version,
        oneThreadBecause: TinyasrWebThreads.unavailable,
      ),
      final reason => TinyasrUnavailable(reason),
    };

/// Fetches the module: the one with threads where more than one is asked for
/// and can be had, else the one with one.
Future<TinyasrBinding> $openLibrary({
  required TinyasrWebFiles web,
  required int threads,
}) => TinyasrBinding$JS.open(web: web, threads: threads);

/// The functions of the modules; the names are theirs.
extension type _Api._(JSObject _) implements JSObject {
  // ignore_for_file: non_constant_identifier_names
  external int tinyasr_alloc(int size);
  external void tinyasr_dealloc(int address, int size);
  external int tinyasr_clock();
  external int tinyasr_web_sources();
  external int tinyasr_web_parallel_for();
  external int tinyasr_version();
  external int tinyasr_load(
    int asr,
    int asrSize,
    int vad,
    int vadSize,
    int error,
    int size,
  );
  external int tinyasr_set_para(
    int models,
    int para,
    int paraSize,
    int error,
    int size,
  );
  external void tinyasr_free(int models);
  external int tinyasr_chunk_ms(int models);
  external int tinyasr_lang_count(int models);
  external int tinyasr_lang(int models, int index);
  external int tinyasr_session_push(int session, int samples, int count);
  external int tinyasr_session_finish(int session);
  external int tinyasr_session_lang(int session);
  external void tinyasr_session_set_context(
    int session,
    int title,
    int description,
    int caption,
    double score,
  );
  external int tinyasr_file_new(
    int models,
    int lang,
    int beam,
    int error,
    int size,
  );
  external void tinyasr_file_set_context(
    int file,
    int title,
    int description,
    int caption,
    double score,
  );
  external void tinyasr_file_push(int file, int samples, int count);
  external void tinyasr_file_finish(int file);
  external int tinyasr_file_lang(int file);
  external int tinyasr_file_next(int file);
  external double tinyasr_file_progress(int file);
  external double tinyasr_file_position(int file);
  external void tinyasr_file_free(int file);
  external int tinylid_load(int model, int size);
  external void tinylid_free(int model);
  external int tinylid_num_languages(int model);
  external int tinylid_language(int model, int index);
  external int tinylid_detect(
    int model,
    int samples,
    int count,
    int candidates,
    int language,
    int languageSize,
    int probability,
  );
  external int tinylid_restrict(
    int model,
    int probabilities,
    int languages,
    int out,
  );
  external int tinylid_set_vad(int model, int vad, int size);
  external JSBigInt tinylid_speech(int model, int samples, int count, int out);
  external int tinylid_log_mel(
    int model,
    int samples,
    int count,
    int sampleRate,
    int out,
  );
  external int tinyasr_session_new(
    int models,
    int lang,
    int clock,
    int beam,
    int lowCpu,
    int error,
    int size,
  );
  external void tinyasr_session_free(int session);
  external int tinylid_predict(
    int model,
    int samples,
    int count,
    int sampleRate,
    int exact,
    int out,
  );
  external int tinylid_predict_parallel(
    int model,
    int samples,
    int count,
    int sampleRate,
    int exact,
    int out,
  );
  external void tinyasr_set_parallel_for(
    int model,
    int function,
    int user,
    int threads,
  );
  external void tinylid_set_parallel_for(
    int model,
    int function,
    int user,
    int threads,
  );
}

@JS('Uint8Array')
extension type _Bytes._(JSObject _) implements JSObject {
  external factory _Bytes(JSObject buffer, int offset, int length);
  external void set(JSUint8Array bytes);
  // A copy, which is not shared even where the memory is.
  external JSUint8Array slice();
}

@JS('Uint8Array')
extension type _Tail._(JSObject _) implements JSObject {
  external factory _Tail(JSObject buffer, int offset);
  external int indexOf(int byte);
}

@JS('performance.now')
external double _now();

@JS('Number')
external double _number(JSBigInt value);

/// The library as a WebAssembly module.
///
/// What ends the process of an app is an error in a page: the module stopped
/// halfway through a call, and its memory cannot be trusted. Every later call
/// fails with [TinyasrFault.crashed], except a release, which does nothing.
final class TinyasrBinding$JS extends TinyasrBinding {
  TinyasrBinding$JS._();

  late final _Api _api;
  late final WasmMemory _memory;
  TinyasrWebThreads? _threads;
  final Map<int, double Function()> _clocks = {};

  /// The clock of the session that runs, when it has its own. The module takes
  /// no function of ours, but asks `env.now` for the time.
  double Function()? _clock;
  TinyasrException? _crash;

  @override
  String? oneThreadBecause;

  /// Opens the module as [$openLibrary] says.
  static Future<TinyasrBinding$JS> open({
    required TinyasrWebFiles web,
    required int threads,
  }) async {
    if (TinyasrWebModule.unsupported case final reason?) {
      throw TinyasrException(TinyasrFault.library, reason);
    }
    String? because;
    if (threads > 1) {
      because = TinyasrWebThreads.unavailable;
      if (because == null) {
        try {
          return await _openThreads(web, threads);
        } on TinyasrException catch (failure) {
          because = failure.message;
        }
      }
    }
    final url = TinyasrWebModule.oneThread(web);
    final module = await TinyasrWebModule.compile(url);
    final binding = TinyasrBinding$JS._()..oneThreadBecause = because;
    final exports = await binding._instantiate(module, url, JSObject());
    binding._memory = exports['memory']! as WasmMemory;
    binding._checkSources(url);
    return binding;
  }

  static Future<TinyasrBinding$JS> _openThreads(
    TinyasrWebFiles web,
    int threads,
  ) async {
    final url = TinyasrWebModule.threads(web);
    final module = await TinyasrWebModule.compile(url);
    final binding = TinyasrBinding$JS._();
    final WasmMemory memory;
    try {
      // The limits native/tool/build_web.sh builds it with.
      memory = binding._memory = WasmMemory(
        WasmMemoryLimits(initial: 1024, maximum: 16384, shared: true),
      );
      // A browser may have no room for the most it could become.
      // ignore: avoid_catches_without_on_clauses
    } catch (error) {
      throw TinyasrException(TinyasrFault.memory, 'no shared memory: $error');
    }
    final exports = await binding._instantiate(
      module,
      url,
      JSObject()
        ..['memory'] = memory
        ..['parallel_for'] = ((int count, int task, int context) {
          binding._threads!.run(count, task, context);
        }).toJS,
    );
    binding
      .._checkSources(url)
      .._threads = await TinyasrWebThreads.start(
        count: threads,
        script: TinyasrWebModule.thread(web),
        module: module,
        memory: memory,
        exports: exports,
      );
    return binding;
  }

  Future<JSObject> _instantiate(
    WasmModule module,
    Uri url,
    JSObject environment,
  ) async {
    environment['now'] = (() => (_clock ?? _seconds)()).toJS;
    try {
      final instance = await WebAssembly.instantiate(
        module,
        JSObject()..['env'] = environment,
      ).toDart;
      _api = instance.exports as _Api;
      return instance.exports;
      // Another module than ours, or no memory for it.
      // ignore: avoid_catches_without_on_clauses
    } catch (error) {
      throw TinyasrException(TinyasrFault.library, '$url: $error');
    }
  }

  static double _seconds() => _now() / 1000;

  /// A module a host serves is not updated with this package.
  void _checkSources(Uri url) {
    final found = _api.has('tinyasr_web_sources')
        ? text(_pointer(() => _api.tinyasr_web_sources()))
        : null;
    if (found != TinyasrWebBuild.sources) {
      throw TinyasrException(
        TinyasrFault.library,
        '$url is of another version of this package',
      );
    }
  }

  // --- Calls ---------------------------------------------------------------

  T _call<T>(T Function() call) {
    if (_crash case final crash?) throw crash;
    try {
      return call();
      // A trap is an error of the browser's, of a kind that differs.
      // ignore: avoid_catches_without_on_clauses
    } catch (error) {
      _threads?.end();
      throw _crash = TinyasrException(
        TinyasrFault.crashed,
        error is TinyasrException ? error.message : '$error',
      );
    }
  }

  int _pointer(int Function() call) => _call(call).toUnsigned(32);

  void _release(void Function() call) {
    if (_crash == null) _call(call);
  }

  // --- Memory --------------------------------------------------------------

  @override
  int allocate(int size) {
    final address = _pointer(() => _api.tinyasr_alloc(size));
    if (address != 0) return address;
    throw TinyasrException(TinyasrFault.memory, 'no memory for $size bytes');
  }

  @override
  void release(int address, int size) =>
      _release(() => _api.tinyasr_dealloc(address, size));

  @override
  void write(int address, Uint8List bytes) =>
      _Bytes(_memory.buffer, address, bytes.length).set(bytes.toJS);

  @override
  Uint8List read(int address, int length) =>
      _Bytes(_memory.buffer, address, length).slice().toDart;

  @override
  String? text(int address) => address == 0
      ? null
      : utf8.decode(read(address, _Tail(_memory.buffer, address).indexOf(0)));

  @override
  bool get opensFiles => false;

  @override
  ({int address, int size}) readFile(String path, TinyasrFault fault) =>
      throw TinyasrException(fault, 'a page has no files: give the bytes');

  @override
  Future<TinyasrModelData> fetch(
    TinyasrModelData model,
    TinyasrFault fault,
  ) async {
    if (model is! TinyasrModelFile) return model;
    // From the browser's memory into the module's, past Dart's.
    final bytes = await TinyasrWebModule.bytes(model.path, fault);
    final address = allocate(math.max(bytes.length, 1));
    _Bytes(_memory.buffer, address, bytes.length).set(bytes);
    return TinyasrModelMemory(address, bytes.length);
  }

  // --- tinyasr.h and tinylid.h ---------------------------------------------

  @override
  int loadFile(int asrPath, int vadPath, int error, int size) =>
      throw UnsupportedError('a page has no files');

  @override
  int setParaFile(int models, int path, int error, int size) =>
      throw UnsupportedError('a page has no files');

  @override
  void setThreads(int models, int threads) => _setThreads(
    threads,
    (pool, count) => _api.tinyasr_set_parallel_for(models, pool, 0, count),
  );

  @override
  void lidSetThreads(int model, int threads) => _setThreads(
    threads,
    (pool, count) => _api.tinylid_set_parallel_for(model, pool, 0, count),
  );

  void _setThreads(int threads, void Function(int pool, int count) set) {
    final most = _threads?.count ?? 1;
    if (most == 1) return;
    _call(
      () => set(
        threads == 1 ? 0 : _api.tinyasr_web_parallel_for(),
        math.min(threads, most),
      ),
    );
  }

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
    final session = _pointer(() {
      _clock = clock;
      return _api.tinyasr_session_new(
        models,
        lang,
        // Without a clock the module takes the sound's own time and never
        // learns that it falls behind.
        _api.tinyasr_clock(),
        beam,
        lowCpu,
        error,
        size,
      );
    });
    _clock = null;
    if (session != 0 && clock != null) _clocks[session] = clock;
    return session;
  }

  int _sessionCall(int session, int Function() call) {
    _clock = _clocks[session];
    try {
      return _pointer(call);
    } finally {
      _clock = null;
    }
  }

  @override
  int sessionPush(int session, int samples, int count) => _sessionCall(
    session,
    () => _api.tinyasr_session_push(session, samples, count),
  );

  @override
  int sessionFinish(int session) =>
      _sessionCall(session, () => _api.tinyasr_session_finish(session));

  @override
  void sessionFree(int session) {
    _release(() => _api.tinyasr_session_free(session));
    _clocks.remove(session);
  }

  @override
  int lidPredict(
    int model,
    int samples,
    int count,
    int sampleRate,
    int exact,
    int out, {
    required bool parallel,
  }) => _call(
    () => parallel
        ? _api.tinylid_predict_parallel(
            model,
            samples,
            count,
            sampleRate,
            exact,
            out,
          )
        : _api.tinylid_predict(model, samples, count, sampleRate, exact, out),
  );

  @override
  int version() => _call(() => _api.tinyasr_version());

  @override
  int load(int asr, int asrSize, int vad, int vadSize, int error, int size) =>
      _pointer(
        () => _api.tinyasr_load(asr, asrSize, vad, vadSize, error, size),
      );

  @override
  int setPara(int models, int para, int paraSize, int error, int size) =>
      _call(() => _api.tinyasr_set_para(models, para, paraSize, error, size));

  @override
  void free(int models) => _release(() => _api.tinyasr_free(models));

  @override
  int chunkMs(int models) => _call(() => _api.tinyasr_chunk_ms(models));

  @override
  int langCount(int models) => _call(() => _api.tinyasr_lang_count(models));

  @override
  int lang(int models, int index) =>
      _pointer(() => _api.tinyasr_lang(models, index));

  @override
  int sessionLang(int session) =>
      _pointer(() => _api.tinyasr_session_lang(session));

  @override
  void sessionSetContext(
    int session,
    int title,
    int description,
    int caption,
    double score,
  ) => _call(
    () => _api.tinyasr_session_set_context(
      session,
      title,
      description,
      caption,
      score,
    ),
  );

  @override
  int fileNew(int models, int lang, int beam, int error, int size) =>
      _pointer(() => _api.tinyasr_file_new(models, lang, beam, error, size));

  @override
  void fileSetContext(
    int file,
    int title,
    int description,
    int caption,
    double score,
  ) => _call(
    () =>
        _api.tinyasr_file_set_context(file, title, description, caption, score),
  );

  @override
  void filePush(int file, int samples, int count) =>
      _call(() => _api.tinyasr_file_push(file, samples, count));

  @override
  void fileFinish(int file) => _call(() => _api.tinyasr_file_finish(file));

  @override
  int fileLang(int file) => _pointer(() => _api.tinyasr_file_lang(file));

  @override
  int fileNext(int file) => _pointer(() => _api.tinyasr_file_next(file));

  @override
  double fileProgress(int file) =>
      _call(() => _api.tinyasr_file_progress(file));

  @override
  double filePosition(int file) =>
      _call(() => _api.tinyasr_file_position(file));

  @override
  void fileFree(int file) => _release(() => _api.tinyasr_file_free(file));

  @override
  int lidLoad(int model, int size) =>
      _pointer(() => _api.tinylid_load(model, size));

  @override
  void lidFree(int model) => _release(() => _api.tinylid_free(model));

  @override
  int lidLanguageCount(int model) =>
      _call(() => _api.tinylid_num_languages(model));

  @override
  int lidLanguage(int model, int index) =>
      _pointer(() => _api.tinylid_language(model, index));

  @override
  int lidDetect(
    int model,
    int samples,
    int count,
    int candidates,
    int language,
    int languageSize,
    int probability,
  ) => _call(
    () => _api.tinylid_detect(
      model,
      samples,
      count,
      candidates,
      language,
      languageSize,
      probability,
    ),
  );

  @override
  int lidRestrict(int model, int probabilities, int languages, int out) =>
      _call(() => _api.tinylid_restrict(model, probabilities, languages, out));

  @override
  int lidSetVad(int model, int vad, int size) =>
      _call(() => _api.tinylid_set_vad(model, vad, size));

  @override
  int lidSpeech(int model, int samples, int count, int out) => _call(
    () => _number(_api.tinylid_speech(model, samples, count, out)).toInt(),
  );

  @override
  int lidLogMel(int model, int samples, int count, int sampleRate, int out) =>
      _call(() => _api.tinylid_log_mel(model, samples, count, sampleRate, out));
}

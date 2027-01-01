import 'dart:convert';
import 'dart:typed_data';

import 'package:tinyasr/src/binding/tinyasr_binding.dart';
import 'package:tinyasr/src/library/tinyasr_exception.dart';

/// The library without a library: memory in a map, answers a test writes, and
/// a failure for what would crash the real one.
final class FakeBinding extends TinyasrBinding {
  final Map<int, Uint8List> _memory = {};
  int _next = 16;

  /// Models, sessions, files and identifiers that were not freed.
  final Set<int> models = {};

  /// By session or file, the models it works on.
  final Map<int, int> runs = {};
  final Set<int> identifiers = {};

  /// The calls made, by the headers' names.
  final List<String> calls = [];

  /// The reason the next load, run or paragraph model is refused with.
  String? refusal;

  /// Whether a refusal leaves the reason as it was.
  bool refusesSilently = false;

  /// What each push answers, then `[]`.
  final List<String> pushes = [];

  /// What a finish answers.
  String finished = '[]';

  /// Called as a step of real work begins.
  void Function(String call)? onWork;

  /// What is thrown by the next step of work, once.
  Exception? breaks;

  List<String> languages = ['en', 'ru'];
  String? detected = 'ru';
  int detectResult = 1;
  double positionPerPiece = 1;

  final Map<int, _FakeFile> _files = {};

  /// Blocks that were not released.
  int get blocks => _memory.length - _strings.length;
  final Map<String, int> _strings = {};

  @override
  String? oneThreadBecause;

  @override
  int allocate(int size) {
    final address = _next;
    _next += (size + 31) ~/ 16 * 16;
    // What was there before is not zeros.
    _memory[address] = Uint8List(size)..fillRange(0, size, 0x2a);
    return address;
  }

  @override
  void release(int address, int size) {
    final block = _memory.remove(address);
    if (block == null || block.length != size) {
      throw StateError('released what is not there: $address, $size');
    }
  }

  (Uint8List, int) _block(int address) {
    for (final MapEntry(:key, :value) in _memory.entries) {
      if (address >= key && address < key + value.length) {
        return (value, address - key);
      }
    }
    throw StateError('no memory at $address');
  }

  @override
  void write(int address, Uint8List bytes) {
    if (bytes.isEmpty) return;
    final (block, at) = _block(address);
    block.setAll(at, bytes);
  }

  @override
  Uint8List read(int address, int length) {
    if (length == 0) return Uint8List(0);
    final (block, at) = _block(address);
    return block.sublist(at, at + length);
  }

  @override
  String? text(int address) {
    if (address == 0) return null;
    final (block, at) = _block(address);
    return utf8.decode(block.sublist(at, block.indexOf(0, at)));
  }

  @override
  bool get opensFiles => true;

  @override
  ({int address, int size}) readFile(String path, TinyasrFault fault) {
    if (path.contains('missing')) throw TinyasrException(fault, 'missing');
    final address = allocate(16);
    return (address: address, size: 16);
  }

  int _string(String text) => _strings.putIfAbsent(text, () {
    final bytes = utf8.encode(text);
    final address = allocate(bytes.length + 1);
    write(address, Uint8List(bytes.length + 1)..setAll(0, bytes));
    return address;
  });

  void _work(String call) {
    calls.add(call);
    onWork?.call(call);
    if (breaks case final failure?) {
      breaks = null;
      throw failure;
    }
  }

  bool _refused(int error) {
    final reason = refusal;
    refusal = null;
    if (reason == null) return false;
    if (!refusesSilently) {
      write(error, Uint8List.fromList([...utf8.encode(reason), 0]));
    }
    return true;
  }

  int _model() {
    models.add(++_next);
    return _next;
  }

  void _use(Iterable<int> alive, int object) {
    if (!alive.contains(object)) throw StateError('used after it was freed');
  }

  void _idle(int model) {
    _use(models, model);
    if (runs.containsValue(model))
      throw StateError('changed while a run is open');
  }

  @override
  int version() => 10;

  @override
  int load(int asr, int asrSize, int vad, int vadSize, int error, int size) {
    _work('load $asrSize $vadSize');
    return _refused(error) ? 0 : _model();
  }

  @override
  int loadFile(int asrPath, int vadPath, int error, int size) {
    _work('load_file ${text(asrPath)} ${text(vadPath)}');
    return _refused(error) ? 0 : _model();
  }

  @override
  int setPara(int models, int para, int paraSize, int error, int size) {
    _idle(models);
    calls.add('set_para $paraSize');
    return _refused(error) ? 0 : 1;
  }

  @override
  int setParaFile(int models, int path, int error, int size) {
    _idle(models);
    calls.add('set_para_file ${text(path)}');
    return _refused(error) ? 0 : 1;
  }

  @override
  void free(int models) {
    _idle(models);
    calls.add('free');
    this.models.remove(models);
  }

  @override
  int chunkMs(int models) => 320;

  @override
  int langCount(int models) => languages.length;

  @override
  int lang(int models, int index) => _string(languages[index]);

  @override
  void setThreads(int models, int threads) {
    _idle(models);
    calls.add('set_threads $threads');
  }

  int _run(int models, int language, int error, String call) {
    _use(this.models, models);
    calls.add('$call ${text(language)}');
    if (!languages.contains(text(language))) refusal ??= 'not its language';
    if (_refused(error)) return 0;
    runs[++_next] = models;
    return _next;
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
  ) => _run(models, lang, error, 'session_new');

  @override
  int sessionPush(int session, int samples, int count) {
    _use(runs.keys, session);
    _work('session_push $count');
    return _string(pushes.isEmpty ? '[]' : pushes.removeAt(0));
  }

  @override
  int sessionFinish(int session) {
    _use(runs.keys, session);
    _work('session_finish');
    return _string(finished);
  }

  @override
  int sessionLang(int session) => _string('ru');

  @override
  void sessionSetContext(
    int session,
    int title,
    int description,
    int caption,
    double score,
  ) => _context(session, title, description, caption, score);

  void _context(
    int run,
    int title,
    int description,
    int caption,
    double score,
  ) {
    _use(runs.keys, run);
    calls.add(
      'set_context ${text(title)} ${text(description)} ${text(caption)} '
      '$score',
    );
  }

  @override
  void sessionFree(int session) => fileFree(session);

  @override
  int fileNew(int models, int lang, int beam, int error, int size) {
    final file = _run(models, lang, error, 'file_new');
    if (file != 0) _files[file] = _FakeFile();
    return file;
  }

  @override
  void fileSetContext(
    int file,
    int title,
    int description,
    int caption,
    double score,
  ) => _context(file, title, description, caption, score);

  @override
  void filePush(int file, int samples, int count) {
    _use(runs.keys, file);
    _files[file]!.seconds += count / 16000;
  }

  @override
  void fileFinish(int file) {
    _use(runs.keys, file);
    _files[file]!.isFinished = true;
  }

  @override
  int fileLang(int file) => _string('ru');

  /// A piece is a second with one word, which is its number.
  @override
  int fileNext(int file) {
    _use(runs.keys, file);
    final state = _files[file]!;
    _work('file_next');
    final left = state.seconds - state.heard;
    if (left <= 0 || (left < 1 && !state.isFinished)) return 0;
    final start = state.heard;
    state.heard += left < 1 ? left : 1;
    return _string(
      '[{"text":"${start.round()}","start":$start,"end":${state.heard}}]',
    );
  }

  @override
  double fileProgress(int file) => _files[file]!.heard / _files[file]!.seconds;

  @override
  double filePosition(int file) => _files[file]!.heard;

  @override
  void fileFree(int file) {
    _use(runs.keys, file);
    calls.add('run_free');
    runs.remove(file);
    _files.remove(file);
  }

  @override
  int lidLoad(int model, int size) {
    _work('lid_load $size');
    if (refusal != null) {
      refusal = null;
      return 0;
    }
    identifiers.add(++_next);
    return _next;
  }

  @override
  void lidFree(int model) {
    _use(identifiers, model);
    identifiers.remove(model);
  }

  @override
  int lidLanguageCount(int model) => 3;

  @override
  int lidLanguage(int model, int index) =>
      _string(['en', 'ru', 'other'][index]);

  @override
  int lidPredict(
    int model,
    int samples,
    int count,
    int sampleRate,
    int exact,
    int out, {
    required bool parallel,
  }) {
    _use(identifiers, model);
    write(out, Float32List.fromList([.25, .5, .25]).buffer.asUint8List());
    return 0;
  }

  @override
  void lidSetThreads(int model, int threads) =>
      calls.add('lid_set_threads $threads');

  @override
  int lidDetect(
    int model,
    int samples,
    int count,
    int candidates,
    int language,
    int languageSize,
    int probability,
  ) {
    _use(identifiers, model);
    _work('lid_detect ${text(candidates)}');
    write(language, Uint8List.fromList([...utf8.encode(detected ?? ''), 0]));
    write(probability, Float32List.fromList([.75]).buffer.asUint8List());
    return detectResult;
  }

  @override
  int lidRestrict(int model, int probabilities, int languages, int out) {
    calls.add('lid_restrict ${text(languages)}');
    write(out, read(probabilities, 12));
    return 0;
  }

  @override
  int lidSetVad(int model, int vad, int size) => size == 0 ? -1 : 0;

  /// Half of the sound is speech.
  @override
  int lidSpeech(int model, int samples, int count, int out) => count ~/ 2;

  @override
  int lidLogMel(int model, int samples, int count, int sampleRate, int out) =>
      0;
}

final class _FakeFile {
  double seconds = 0;
  double heard = 0;
  bool isFinished = false;
}

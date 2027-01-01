import 'dart:convert';
import 'dart:typed_data';

import 'package:tinyasr/src/binding/tinyasr_binding.dart';
import 'package:tinyasr/src/library/tinyasr_exception.dart';

/// The library without a library: memory in a map, answers a test writes, and
/// a [StateError] for what would crash the real one. `FakeTinyasr` is the way
/// to it.
final class FakeTinyasrBinding extends TinyasrBinding {
  /// Creates it with nothing loaded.
  FakeTinyasrBinding();

  final Map<int, Uint8List> _memory = {};
  int _next = 16;

  /// Models that were not freed.
  final Set<int> models = {};

  /// By session or file, the models it works on.
  final Map<int, int> runs = {};

  /// Identifiers that were not freed.
  final Set<int> identifiers = {};

  /// The calls made, by the headers' names.
  final List<String> calls = [];

  /// The reason the next load, run or paragraph model is refused with.
  String? refusal;

  /// The paths of recognizers and paragraph models that never load.
  final Set<String> refusedFiles = {};

  /// Whether a refusal leaves the reason as it was.
  bool refusesSilently = false;

  /// What a sound says in each second of it, by the second's number; null for
  /// silence.
  String? Function(int second) wordAt = (second) => '$second';

  /// What the next pushes answer, as the library writes it; after them what
  /// [wordAt] says.
  final List<String> pushes = [];

  /// What a finish answers in place of what [wordAt] says.
  String? finished;

  /// Called as a step of real work begins.
  void Function(String call)? onWork;

  /// What is thrown by the next step of work, once.
  Exception? breaks;

  /// What the models hear.
  List<String> languages = ['en', 'ru'];

  /// What an identifier finds, and what it answers: 1 found, 0 nobody speaks.
  String? detected = 'ru';

  /// See [detected].
  int detectResult = 1;

  /// How likely [detected] is.
  double probability = .75;

  /// What an identifier tells apart, and the share each has in any sound.
  Map<String, double> shares = {'en': .25, 'ru': .5, 'other': .25};

  /// How much of a sound is speech.
  double speechShare = .5;

  final Map<int, _FakeSound> _sounds = {};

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
    _refuseFile(asrPath);
    return _refused(error) ? 0 : _model();
  }

  void _refuseFile(int path) {
    if (refusedFiles.contains(text(path))) refusal = 'not a model';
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
    _refuseFile(path);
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
    _sounds[_next] = _FakeSound();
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
    final sound = _sounds[session]!;
    final before = sound.seconds.ceil();
    sound.seconds += count / 16000;
    if (pushes.isNotEmpty) return _string(pushes.removeAt(0));
    // A word is open from the second it is said in, until the finish.
    return _string(
      sound.seconds.ceil() == before
          ? '[]'
          : '[{"type":"partial","open":${_words(0, sound)},"tail":[]}]',
    );
  }

  @override
  int sessionFinish(int session) {
    _use(runs.keys, session);
    _work('session_finish');
    return _string(
      finished ??
          '[{"type":"commit","words":${_words(0, _sounds[session]!)}},'
              '{"type":"partial","open":[],"tail":[]}]',
    );
  }

  /// What was said in the seconds from [first] to the end of [sound].
  String _words(int first, _FakeSound sound) => jsonEncode([
    for (var second = first; second < sound.seconds; second++)
      if (wordAt(second) case final word?)
        {'text': word, 'start': second, 'end': second + .5},
  ]);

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
  int fileNew(int models, int lang, int beam, int error, int size) =>
      _run(models, lang, error, 'file_new');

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
    _sounds[file]!.seconds += count / 16000;
  }

  @override
  void fileFinish(int file) {
    _use(runs.keys, file);
    _sounds[file]!.isFinished = true;
  }

  @override
  int fileLang(int file) => _string('ru');

  /// A piece is a second.
  @override
  int fileNext(int file) {
    _use(runs.keys, file);
    _work('file_next');
    final sound = _sounds[file]!;
    final left = sound.seconds - sound.heard;
    if (left <= 0 || (left < 1 && !sound.isFinished)) return 0;
    final second = sound.heard.round();
    sound.heard += left < 1 ? left : 1;
    final word = wordAt(second);
    return _string(
      jsonEncode([
        if (word != null) {'text': word, 'start': second, 'end': sound.heard},
      ]),
    );
  }

  @override
  double fileProgress(int file) =>
      _sounds[file]!.heard / _sounds[file]!.seconds;

  @override
  double filePosition(int file) => _sounds[file]!.heard;

  @override
  void fileFree(int file) {
    _use(runs.keys, file);
    calls.add('run_free');
    runs.remove(file);
    _sounds.remove(file);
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
  int lidLanguageCount(int model) => shares.length;

  @override
  int lidLanguage(int model, int index) =>
      _string(shares.keys.elementAt(index));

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
    _work('lid_predict $count');
    write(out, Float32List.fromList([...shares.values]).buffer.asUint8List());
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
    write(
      probability,
      Float32List.fromList([this.probability]).buffer.asUint8List(),
    );
    return detectResult;
  }

  @override
  int lidRestrict(int model, int probabilities, int languages, int out) {
    calls.add('lid_restrict ${text(languages)}');
    write(out, read(probabilities, shares.length * 4));
    return 0;
  }

  @override
  int lidSetVad(int model, int vad, int size) => size == 0 ? -1 : 0;

  @override
  int lidSpeech(int model, int samples, int count, int out) =>
      (count * speechShare).round();

  @override
  int lidLogMel(int model, int samples, int count, int sampleRate, int out) =>
      0;
}

final class _FakeSound {
  double seconds = 0;
  double heard = 0;
  bool isFinished = false;
}

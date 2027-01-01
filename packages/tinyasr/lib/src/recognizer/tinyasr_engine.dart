import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:tinyasr/src/binding/tinyasr_binding.dart';
import 'package:tinyasr/src/library/tinyasr_cpu.dart';
import 'package:tinyasr/src/library/tinyasr_event.dart';
import 'package:tinyasr/src/library/tinyasr_exception.dart';
import 'package:tinyasr/src/library/tinyasr_library.dart';
import 'package:tinyasr/src/library/tinyasr_model_data.dart';
import 'package:tinyasr/src/library/tinyasr_models.dart';
import 'package:tinyasr/src/library/tinylid_model.dart';
import 'package:tinyasr/src/recognizer/tinyasr_message.dart';

/// What runs in the isolate or the worker of a recogniser: it holds the library
/// and decides what it works on next. The same code in both.
///
/// Every call into the library blocks, so requests are looked at only between
/// two steps, and a step is kept short.
final class TinyasrEngine {
  /// Creates an engine over the library [open] gives, telling its replies to
  /// [tell].
  ///
  /// [rest] gives the thread back for a moment, so that waiting requests come
  /// in. [threads] and [cores] are `TinyasrRecognizer`'s.
  TinyasrEngine({
    required Future<TinyasrLibrary> Function() open,
    required this.tell,
    required this.rest,
    required this.threads,
    required this.cores,
  }) : _open = open;

  final Future<TinyasrLibrary> Function() _open;

  /// Takes the replies.
  final void Function(TinyasrReply reply) tell;

  /// See the constructor.
  final Future<void> Function() rest;

  /// See the constructor.
  final int threads;

  /// See the constructor.
  final Set<int> cores;

  /// How much sound one step takes in: of live sound what the models hear at a
  /// time, of a recording a second.
  static const _liveStep = 5120;
  static const _fileStep = 16000;

  // One opening for all who ask; a failure too is kept.
  late final Future<TinyasrLibrary> _library = _open();

  final Map<int, TinyasrModels> _models = {};
  final Map<int, TinylidModel> _identifiers = {};
  final Map<int, _Run> _runs = {};
  final Set<Future<void>> _answering = {};
  bool _isWorking = false;
  bool _isClosed = false;
  TinyasrException? _crash;

  /// Takes a request. Those that start with the library's work are answered
  /// when it is done.
  void receive(TinyasrRequest request) {
    if (_isClosed) return;
    switch (request) {
      case TinyasrOpen(:final id):
        _answer(id, () async {
          final library = await _library;
          return TinyasrOpened(
            id,
            version: library.version,
            oneThreadBecause: library.oneThreadBecause,
          );
        });
      case final TinyasrLoad request:
        _answer(request.id, () => _load(request));
      case final TinyasrLoadIdentifier request:
        _answer(request.id, () => _loadIdentifier(request));
      case TinyasrUnload(:final id, :final loaded):
        _answer(id, () async {
          _release(loaded);
          return TinyasrAnswered(id);
        });
      case final TinyasrStart request:
        _start(request);
      case TinyasrAdd(:final run, :final samples):
        _runs[run]?.add(samples);
        unawaited(_work());
      case TinyasrFinish(:final run):
        _runs[run]?.isFinished = true;
        unawaited(_work());
      case TinyasrCancel(:final run):
        // One that has ended was told so already.
        if (_runs[run] case final cancelled?) _end(cancelled);
        unawaited(_work());
      case final TinyasrIdentify request:
        _answer(request.id, () async => _identify(request));
      case final TinyasrShare request:
        _answer(request.id, () async => _share(request));
      case TinyasrClose(:final id):
        _isClosed = true;
        unawaited(_close(id));
    }
  }

  /// Releases everything, after the loads that are under way: what they have
  /// in memory would stay there.
  Future<void> _close(int id) async {
    await Future.wait(_answering.toList());
    [..._models.keys, ..._identifiers.keys].forEach(_release);
    tell(TinyasrAnswered(id));
  }

  /// Tells what [work] gives for the call [id], or how it failed.
  void _answer(int id, Future<TinyasrReply> Function() work) {
    final answering = _tellOf(id, work);
    _answering.add(answering);
    unawaited(answering.whenComplete(() => _answering.remove(answering)));
  }

  Future<void> _tellOf(int id, Future<TinyasrReply> Function() work) async {
    try {
      if (_crash case final crash?) throw crash;
      tell(await work());
    } on TinyasrException catch (reason) {
      tell(TinyasrCallFailed(id, reason));
      _watch(reason);
    }
  }

  // --- Models ---------------------------------------------------------------

  Future<TinyasrReply> _load(TinyasrLoad request) async {
    final TinyasrLoad(:id, :recognizer, :voiceDetector, :paragraphs) = request;
    final library = await _library;
    return _withFiles(
      library.binding,
      [
        (recognizer, TinyasrFault.recognizer),
        (voiceDetector, TinyasrFault.voiceDetector),
        if (paragraphs != null) (paragraphs, TinyasrFault.paragraphs),
      ],
      (files) {
        final models = library.loadModels(
          recognizer: files[0],
          voiceDetector: files[1],
        );
        try {
          models.setThreads(threads);
          if (paragraphs != null) models.setParagraphs(files[2]);
        } on TinyasrException {
          models.close();
          rethrow;
        }
        _models[id] = models;
        return TinyasrLoaded(
          id,
          languages: models.languages,
          chunk: models.chunk,
        );
      },
    );
  }

  Future<TinyasrReply> _loadIdentifier(TinyasrLoadIdentifier request) async {
    final TinyasrLoadIdentifier(:id, :model, :voiceDetector) = request;
    final library = await _library;
    return _withFiles(
      library.binding,
      [
        (model, TinyasrFault.identifier),
        (voiceDetector, TinyasrFault.voiceDetector),
      ],
      (files) {
        final identifier = library.loadIdentifier(files[0]);
        try {
          identifier.setVoiceDetector(files[1]);
        } on TinyasrException {
          identifier.close();
          rethrow;
        }
        _identifiers[id] = identifier;
        return TinyasrLoaded(
          id,
          languages: identifier.languages,
          chunk: Duration.zero,
        );
      },
    );
  }

  /// Runs [load] with the files ready, and releases what of them is in the
  /// library's memory, however it goes.
  Future<TinyasrReply> _withFiles(
    TinyasrBinding binding,
    List<(TinyasrModelData, TinyasrFault)> files,
    TinyasrReply Function(List<TinyasrModelData> files) load,
  ) async {
    final ready = [for (final (file, _) in files) file];
    try {
      for (final (index, (file, fault)) in files.indexed) {
        ready[index] = await binding.fetch(file, fault);
      }
      return _held(() => load(ready));
    } finally {
      for (final TinyasrModelMemory(:address, :size)
          in ready.whereType<TinyasrModelMemory>()) {
        binding.release(address, size);
      }
    }
  }

  void _release(int loaded) {
    final models = _models.remove(loaded);
    if (models != null) {
      _runs.values.where((run) => run.models == models).toList().forEach(_end);
      models.close();
    }
    _identifiers.remove(loaded)?.close();
  }

  TinyasrReply _identify(TinyasrIdentify request) {
    final TinyasrIdentify(:id, :samples, :candidates) = request;
    final identifier = _identifiers[request.identifier]!;
    return _held(() {
      final speech = identifier.speech(samples);
      final found = speech.isEmpty
          ? null
          : identifier.detect(samples, candidates: candidates);
      return TinyasrIdentified(
        id,
        language: found?.language,
        probability: found?.probability ?? 0,
        speech: _lengthOf(speech.length),
      );
    });
  }

  TinyasrReply _share(TinyasrShare request) {
    final TinyasrShare(:id, :speech, :candidates) = request;
    final identifier = _identifiers[request.identifier]!;
    return _held(() {
      final shares = identifier.predict(speech);
      return TinyasrShared(
        id,
        shares: Map.fromIterables(
          identifier.languages,
          candidates == null ? shares : identifier.restrict(shares, candidates),
        ),
      );
    });
  }

  // --- Runs -----------------------------------------------------------------

  void _start(TinyasrStart request) {
    final models = _models[request.models];
    if (_crash case final crash?) return _refuse(request.run, crash);
    // The models went while the request was on its way.
    if (models == null) return tell(TinyasrEnded(request.run));
    try {
      _runs[request.run] = request.isLive
          ? _Live(
              request.run,
              models,
              models.startSession(
                language: request.language,
                beam: request.beam,
                lowCpu: request.lowCpu,
              )..setContext(request.context),
            )
          : _File(
              request.run,
              models,
              models.startFile(language: request.language, beam: request.beam)
                ..setContext(request.context),
            );
    } on TinyasrException catch (reason) {
      _refuse(request.run, reason);
      _watch(reason);
    }
    unawaited(_work());
  }

  void _refuse(int run, TinyasrException reason) {
    tell(TinyasrTold(run, TinyasrFailed(reason)));
    tell(TinyasrEnded(run));
  }

  /// Releases [run] and says so.
  void _end(_Run run) {
    _runs.remove(run.id);
    run.close();
    tell(TinyasrEnded(run.id));
  }

  /// Works until nothing is left to do, with a rest after each step.
  Future<void> _work() async {
    if (_isWorking) return;
    _isWorking = true;
    try {
      while (!_isClosed && _step()) {
        await rest();
      }
    } finally {
      _isWorking = false;
    }
  }

  /// Does the next step; whether there was one.
  bool _step() {
    for (final run in _runs.values.whereType<_Live>()) {
      if (!run.hasWork) continue;
      // To the end of the line, so that two live runs take turns.
      _runs[run.id] = _runs.remove(run.id)! as _Live;
      _guarded(run, () => _hearLive(run));
      return true;
    }
    final file = _runs.values.whereType<_File>().firstOrNull;
    if (file == null) return false;
    if (!file.hasTurn) {
      file.hasTurn = true;
      tell(TinyasrHeard(file.id));
    }
    if (!file.hasWork) return false;
    _guarded(file, () => _hearFile(file));
    return true;
  }

  void _guarded(_Run run, void Function() step) {
    try {
      step();
    } on TinyasrException catch (reason) {
      tell(TinyasrTold(run.id, TinyasrFailed(reason)));
      _end(run);
      _watch(reason);
    }
  }

  void _hearLive(_Live run) {
    final samples = run.take(_liveStep);
    final events = _held(
      () => samples == null ? run.session.finish() : run.session.push(samples),
    );
    for (final event in events) {
      tell(TinyasrTold(run.id, event));
    }
    if (samples != null) {
      run.heard += samples.length;
      return tell(TinyasrTold(run.id, TinyasrProgress(_lengthOf(run.heard))));
    }
    tell(TinyasrTold(run.id, const TinyasrDone()));
    _end(run);
  }

  void _hearFile(_File run) {
    if (!run.hasPiece) {
      final chunks = run.waiting.length;
      if (run.take(_fileStep) case final samples?) {
        run.file.push(samples);
        if (run.waiting.length < chunks) tell(TinyasrHeard(run.id));
      } else {
        run.file.finish();
        run.isLast = true;
      }
    }
    final before = run.position;
    final words = _held(run.file.next);
    run
      ..hasPiece = words != null
      ..position = run.file.position;
    if (words != null && words.isNotEmpty) {
      tell(TinyasrTold(run.id, TinyasrCommitted(words)));
    }
    if (run.position > before) {
      tell(TinyasrTold(run.id, TinyasrProgress(run.position)));
    }
    if (words == null && run.isLast) {
      tell(TinyasrTold(run.id, const TinyasrDone()));
      _end(run);
    }
  }

  T _held<T>(T Function() call) => TinyasrCpu.holding(cores, call);

  /// After a breakdown nothing the library holds can be used again.
  void _watch(TinyasrException reason) {
    if (reason.fault != TinyasrFault.crashed || _crash != null) return;
    _crash = reason;
    for (final run in _runs.values.toList()) {
      tell(TinyasrTold(run.id, TinyasrFailed(reason)));
      _end(run);
    }
  }

  static Duration _lengthOf(int samples) =>
      Duration(microseconds: samples * 1000000 ~/ 16000);
}

/// A run and the sound that waits for it.
sealed class _Run {
  _Run(this.id, this.models);

  final int id;
  final TinyasrModels models;
  final Queue<Float32List> waiting = Queue();

  /// How much of the first of [waiting] is taken.
  int _taken = 0;
  bool isFinished = false;

  void add(Float32List samples) {
    if (samples.isNotEmpty) waiting.add(samples);
  }

  bool get hasWork => waiting.isNotEmpty || isFinished;

  /// The next [most] samples, or fewer at the end of a chunk; null when none
  /// wait.
  Float32List? take(int most) {
    if (waiting.isEmpty) return null;
    final chunk = waiting.first;
    final end = math.min(_taken + most, chunk.length);
    final taken = Float32List.sublistView(chunk, _taken, end);
    _taken = end;
    if (end == chunk.length) {
      waiting.removeFirst();
      _taken = 0;
    }
    return taken;
  }

  void close();
}

final class _Live extends _Run {
  _Live(super.id, super.models, this.session);

  final TinyasrSession session;
  int heard = 0;

  @override
  void close() => session.close();
}

final class _File extends _Run {
  _File(super.id, super.models, this.file);

  final TinyasrFile file;

  /// Whether it has asked for its sound.
  bool hasTurn = false;

  /// Whether the last piece may be followed by another from the same sound.
  bool hasPiece = false;
  bool isLast = false;
  Duration position = Duration.zero;

  @override
  bool get hasWork => hasPiece || isLast || super.hasWork;

  @override
  void close() => file.close();
}

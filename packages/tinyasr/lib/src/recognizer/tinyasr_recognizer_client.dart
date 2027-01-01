import 'dart:async';
import 'dart:typed_data';

import 'package:tinyasr/src/library/tinyasr_arguments.dart';
import 'package:tinyasr/src/library/tinyasr_availability.dart';
import 'package:tinyasr/src/library/tinyasr_context.dart';
import 'package:tinyasr/src/library/tinyasr_event.dart';
import 'package:tinyasr/src/library/tinyasr_exception.dart';
import 'package:tinyasr/src/library/tinyasr_library.dart';
import 'package:tinyasr/src/library/tinyasr_model_data.dart';
import 'package:tinyasr/src/recognizer/tinyasr_link.dart';
import 'package:tinyasr/src/recognizer/tinyasr_message.dart';
import 'package:tinyasr/src/recognizer/tinyasr_recognizer.dart';

/// The caller's side of a recogniser: it numbers calls and runs, sends them
/// over a link and hands out what comes back.
final class TinyasrRecognizerClient implements TinyasrRecognizer {
  /// Creates a recogniser that starts its engine with [_start] at the first
  /// call. [hasLibrary] says whether there is one to start, as
  /// [TinyasrLibrary.availability] does without it.
  TinyasrRecognizerClient(this._start, {bool Function()? hasLibrary})
    : _hasLibrary =
          hasLibrary ?? (() => TinyasrLibrary.availability is TinyasrAvailable);

  final Future<TinyasrLink> Function() _start;
  final bool Function() _hasLibrary;
  Future<TinyasrLink?>? _starting;
  final Map<int, Completer<TinyasrReply>> _calls = {};
  final Map<int, _Run> _runs = {};
  int _lastId = 0;
  TinyasrException? _lost;
  Future<void>? _closing;

  /// Null when the isolate or the worker did not start, which counts as lost.
  Future<TinyasrLink?> get _link => _starting ??= () async {
    try {
      final link = await _start();
      link.listen(onReply: _onReply, onLost: _onLost);
      return link;
      // A system or a browser that allows no more of them, in its own words.
      // ignore: avoid_catches_without_on_clauses
    } catch (error) {
      _onLost('$error');
      return null;
    }
  }();

  void _checkOpen() {
    if (_closing != null) throw StateError('The recogniser is closed.');
  }

  void _send(TinyasrRequest Function(TinyasrLink link) request) => unawaited(
    _link.then((link) {
      if (link != null && _lost == null) link.send(request(link));
    }),
  );

  Future<TinyasrReply> _ask(
    TinyasrRequest Function(int id, TinyasrLink link) request,
  ) {
    if (_lost case final lost?) return Future.error(lost, StackTrace.current);
    final id = ++_lastId;
    final answer = _calls[id] = Completer();
    _send((link) => request(id, link));
    return answer.future;
  }

  void _onReply(TinyasrReply reply) {
    switch (reply) {
      case TinyasrOpened(:final id) ||
          TinyasrLoaded(:final id) ||
          TinyasrAnswered(:final id) ||
          TinyasrIdentified(:final id) ||
          TinyasrShared(:final id):
        _calls.remove(id)?.complete(reply);
      case TinyasrCallFailed(:final id, :final reason):
        _calls.remove(id)?.completeError(reason, StackTrace.current);
      case TinyasrTold(:final run, :final event):
        _runs[run]?._tell(event);
      case TinyasrHeard(:final run):
        if (_runs[run] case final _FileRun run) run._onHeard();
      case TinyasrEnded(:final run):
        _runs.remove(run)?._end();
    }
  }

  void _onLost(String reason) {
    final lost = _lost = TinyasrException(TinyasrFault.crashed, reason);
    final calls = _calls.values.toList();
    _calls.clear();
    for (final call in calls) {
      call.completeError(lost, StackTrace.current);
    }
    final runs = _runs.values.toList();
    _runs.clear();
    for (final run in runs) {
      run
        .._tell(TinyasrFailed(lost))
        .._end();
    }
  }

  @override
  Future<TinyasrAvailability> availability() async {
    _checkOpen();
    try {
      final reply = await _ask((id, _) => TinyasrOpen(id)) as TinyasrOpened;
      return TinyasrAvailable(
        version: reply.version,
        oneThreadBecause: reply.oneThreadBecause,
      );
    } on TinyasrException catch (reason) {
      return TinyasrUnavailable(reason.message, mayOpenLater: _hasLibrary());
    }
  }

  @override
  Future<TinyasrLoadedModels> loadModels({
    required TinyasrModelData recognizer,
    required TinyasrModelData voiceDetector,
    TinyasrModelData? paragraphs,
  }) async {
    _checkOpen();
    final reply =
        await _ask(
              (id, link) => TinyasrLoad(
                id,
                recognizer: link.ship(recognizer),
                voiceDetector: link.ship(voiceDetector),
                paragraphs: paragraphs == null ? null : link.ship(paragraphs),
              ),
            )
            as TinyasrLoaded;
    return _Models(this, reply);
  }

  @override
  Future<TinyasrLoadedIdentifier> loadIdentifier({
    required TinyasrModelData model,
    required TinyasrModelData voiceDetector,
  }) async {
    _checkOpen();
    final reply =
        await _ask(
              (id, link) => TinyasrLoadIdentifier(
                id,
                model: link.ship(model),
                voiceDetector: link.ship(voiceDetector),
              ),
            )
            as TinyasrLoaded;
    return _Identifier(this, reply.id);
  }

  Future<void> _unload(int loaded) async {
    // All is gone, or about to go.
    if (_closing != null || _lost != null) return;
    await _ask((id, _) => TinyasrUnload(id, loaded));
  }

  @override
  Future<void> close() => _closing ??= () async {
    final starting = _starting;
    if (starting == null) return;
    if (_lost == null) {
      for (final run in _runs.values.toList()) {
        unawaited(run.cancel());
      }
      try {
        await _ask((id, _) => TinyasrClose(id));
      } on TinyasrException {
        // It was lost on the way: there is nothing left to release.
      }
    }
    await (await starting)?.end();
    // Calls the engine had no time for.
    _onLost('the recogniser was closed');
  }();
}

final class _Models implements TinyasrLoadedModels {
  _Models(this._recognizer, TinyasrLoaded loaded)
    : _id = loaded.id,
      languages = List.unmodifiable(loaded.languages),
      chunk = loaded.chunk;

  final TinyasrRecognizerClient _recognizer;
  final int _id;
  Future<void>? _unloading;

  @override
  final List<String> languages;

  @override
  final Duration chunk;

  R _start<R extends _Run>(
    R run, {
    required String language,
    required int beam,
    required bool lowCpu,
    required TinyasrContext? context,
  }) {
    _recognizer._checkOpen();
    if (_unloading != null) throw StateError('The models are unloaded.');
    TinyasrArguments.text(language, 'language');
    TinyasrArguments.beam(beam);
    if (context != null) TinyasrArguments.context(context);
    if (_recognizer._lost case final lost?) {
      return run
        .._tell(TinyasrFailed(lost))
        .._end();
    }
    _recognizer
      .._runs[run._id] = run
      .._send(
        (_) => TinyasrStart(
          run._id,
          models: _id,
          isLive: run is _LiveRun,
          language: language,
          beam: beam,
          lowCpu: lowCpu,
          context: context,
        ),
      );
    return run;
  }

  @override
  TinyasrLiveRun startLive({
    required String language,
    int beam = 0,
    bool lowCpu = false,
    TinyasrContext? context,
  }) => _start<_LiveRun>(
    _LiveRun(_recognizer, ++_recognizer._lastId),
    language: language,
    beam: beam,
    lowCpu: lowCpu,
    context: context,
  );

  @override
  TinyasrRun startFile({
    required String language,
    required Stream<Float32List> sound,
    int beam = 0,
    TinyasrContext? context,
  }) => _start<_FileRun>(
    _FileRun(_recognizer, ++_recognizer._lastId, sound),
    language: language,
    beam: beam,
    lowCpu: false,
    context: context,
  );

  @override
  Future<void> unload() => _unloading ??= _recognizer._unload(_id);
}

final class _Identifier implements TinyasrLoadedIdentifier {
  _Identifier(this._recognizer, this._id);

  final TinyasrRecognizerClient _recognizer;
  final int _id;
  Future<void>? _unloading;

  @override
  Future<TinyasrSpokenLanguage> identify(
    Float32List samples, {
    List<String>? candidates,
  }) async {
    _check(samples, candidates);
    final reply =
        await _recognizer._ask(
              (id, _) => TinyasrIdentify(
                id,
                identifier: _id,
                samples: samples,
                candidates: candidates,
              ),
            )
            as TinyasrIdentified;
    return TinyasrSpokenLanguage(
      language: reply.language,
      probability: reply.probability,
      speech: reply.speech,
    );
  }

  @override
  Future<Map<String, double>> sharesOf(
    Float32List speech, {
    List<String>? candidates,
  }) async {
    _check(speech, candidates);
    final reply =
        await _recognizer._ask(
              (id, _) => TinyasrShare(
                id,
                identifier: _id,
                speech: speech,
                candidates: candidates,
              ),
            )
            as TinyasrShared;
    return reply.shares;
  }

  void _check(Float32List samples, List<String>? candidates) {
    _recognizer._checkOpen();
    if (_unloading != null) throw StateError('The identifier is unloaded.');
    TinyasrArguments.samples(samples);
    TinyasrArguments.codes(candidates, 'candidates');
  }

  @override
  Future<void> unload() => _unloading ??= _recognizer._unload(_id);
}

sealed class _Run implements TinyasrRun {
  _Run(this._recognizer, this._id);

  final TinyasrRecognizerClient _recognizer;
  final int _id;
  final StreamController<TinyasrEvent> _events = StreamController();
  final Completer<void> _ended = Completer();

  /// Nothing is told after a cancel, nor after the last event.
  bool _isOver = false;

  @override
  Stream<TinyasrEvent> get events => _events.stream;

  void _tell(TinyasrEvent event) {
    if (_isOver) return;
    _events.add(event);
    if (event is TinyasrDone || event is TinyasrFailed) _stop();
  }

  /// Takes no more, without waiting for the engine.
  void _stop() {
    _isOver = true;
    // Completes only once somebody listens.
    unawaited(_events.close());
  }

  /// The engine has let go of it.
  void _end() {
    if (!_isOver) _stop();
    if (!_ended.isCompleted) _ended.complete();
  }

  @override
  Future<void> cancel() {
    if (!_isOver) {
      _stop();
      _recognizer._send((_) => TinyasrCancel(_id));
    }
    return _ended.future;
  }
}

final class _LiveRun extends _Run implements TinyasrLiveRun {
  _LiveRun(super._recognizer, super._id);

  bool _isFinished = false;

  @override
  void add(Float32List samples) {
    if (_isOver) return;
    if (_isFinished) throw StateError('The sound was finished.');
    TinyasrArguments.samples(samples);
    // The caller may fill the same list again at once, while the engine is
    // still being started.
    final copy = Float32List.fromList(samples);
    _recognizer._send((_) => TinyasrAdd(_id, copy));
  }

  @override
  void finish() {
    if (_isOver || _isFinished) return;
    _isFinished = true;
    _recognizer._send((_) => TinyasrFinish(_id));
  }
}

final class _FileRun extends _Run {
  _FileRun(super._recognizer, super._id, this._sound);

  final Stream<Float32List> _sound;
  StreamSubscription<Float32List>? _listening;

  /// How many chunks are with the engine, and how many at most: one it hears
  /// and one that waits.
  int _ahead = 0;
  static const _most = 2;

  void _onHeard() {
    if (_isOver) return;
    final listening = _listening;
    if (listening != null) {
      _ahead--;
      if (listening.isPaused) listening.resume();
      return;
    }
    _listening = _sound.listen(
      _onSound,
      onError: (Object error) => _fail('its stream failed: $error'),
      onDone: () {
        if (!_isOver) _recognizer._send((_) => TinyasrFinish(_id));
      },
      cancelOnError: true,
    );
  }

  void _onSound(Float32List samples) {
    if (_isOver || samples.isEmpty) return;
    try {
      TinyasrArguments.samples(samples);
      // A decoder's mistake, which only this run should feel.
      // ignore: avoid_catching_errors
    } on ArgumentError catch (error) {
      return _fail('$error');
    }
    _recognizer._send((_) => TinyasrAdd(_id, samples));
    if (++_ahead >= _most) _listening!.pause();
  }

  void _fail(String reason) {
    _tell(TinyasrFailed(TinyasrException(TinyasrFault.sound, reason)));
    _recognizer._send((_) => TinyasrCancel(_id));
  }

  @override
  void _stop() {
    super._stop();
    unawaited(_listening?.cancel());
  }
}

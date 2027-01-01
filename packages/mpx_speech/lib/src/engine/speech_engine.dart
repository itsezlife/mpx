import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/src/engine/speech_engine_policy.dart';
import 'package:mpx_speech/src/engine/speech_processor.dart';
import 'package:mpx_speech/src/language/language_shares.dart';
import 'package:mpx_speech/src/models/speech_model_delivery.dart';
import 'package:mpx_speech/src/models/speech_model_file.dart';
import 'package:mpx_speech/src/models/speech_model_storage.dart';
import 'package:tinyasr/tinyasr.dart';

/// For whom the engine works.
enum SpeechPriority {
  /// Somebody speaks now. It begins at once, and clips give way to it.
  live,

  /// A recording. One is heard at a time, in the order they came, while nobody
  /// speaks.
  clip,
}

/// Why a [SpeechTurn] is over.
enum SpeechTurnLoss {
  /// Its owner ended it, or the engine was disposed.
  ended,

  /// Live speech began: a clip takes another turn and begins anew.
  gaveWay,

  /// The system is short of memory.
  memory,

  /// The engine broke down. Another turn has a new one.
  crashed,
}

/// A [SpeechTurn] was over before what was asked of it was done.
final class SpeechTurnLost implements Exception {
  /// Creates the failure.
  const SpeechTurnLost(this.loss);

  /// Why.
  final SpeechTurnLoss loss;

  @override
  String toString() => 'SpeechTurnLost(${loss.name})';
}

/// The engine of recognition on the device: one for the app, shared by live
/// speech and clips.
///
/// Who wants something heard takes a [turn] and gives it back. Behind it:
///
/// - **One recogniser is in memory**, and the old one is gone before the new
///   one comes. Live speech that needs another one than live speech before it
///   waits until that is over. The identifier is small and stays beside it.
/// - **Everything leaves the memory** a while after the last use, and when the
///   system warns that memory is short.
/// - **An engine that broke down is replaced** for the next turn.
/// - **One that did not open is tried again** at the next use, but not at once.
///   Where there is none on the device, nothing is tried any more.
/// - **A file the engine refuses** is discarded; the next delivery fetches it
///   again, or says that it is no good.
/// - Threads, beams and the rest are [policy]'s.
final class SpeechEngine {
  /// Creates the engine. Nothing is started before the first use.
  ///
  /// [discard] takes a file that does not load (`SpeechModelStore.discard`).
  /// [isHot] says that the device has to cool (its thermal state is serious or
  /// worse), [memoryWarning] tells when the system warns of its memory.
  /// [web] is where a page finds the engine's files. [onError] hears what went
  /// wrong with a file, and why the engine broke down or did not open, for a
  /// log. [open] makes the recogniser itself, for a test.
  SpeechEngine({
    required this.policy,
    required Future<void> Function(SpeechModelData file) discard,
    SpeechProcessor? processor,
    ValueListenable<bool>? isHot,
    Listenable? memoryWarning,
    TinyasrWebFiles web = const TinyasrWebFiles(),
    void Function(Object error, StackTrace stackTrace)? onError,
    TinyasrRecognizer Function(SpeechEngineSetup setup)? open,
  }) : _discard = discard,
       _processor = processor,
       _isHot = isHot,
       _memoryWarning = memoryWarning,
       _onError = onError,
       _make =
           open ??
           ((setup) => TinyasrRecognizer(
             threads: setup.threads,
             cores: setup.cores,
             web: web,
           )) {
    _isHot?.addListener(_goOn);
    _memoryWarning?.addListener(_onMemoryWarning);
  }

  /// What it may take of the device.
  final SpeechEnginePolicy policy;

  final Future<void> Function(SpeechModelData file) _discard;
  final SpeechProcessor? _processor;
  final ValueListenable<bool>? _isHot;
  final Listenable? _memoryWarning;
  final void Function(Object error, StackTrace stackTrace)? _onError;
  final TinyasrRecognizer Function(SpeechEngineSetup setup) _make;

  final ValueNotifier<TinyasrAvailability?> _availability = ValueNotifier(null);

  /// The engine in memory, or on its way there.
  Future<_Opened>? _opened;

  /// The one before it, on its way out.
  Future<void> _closing = Future.value();

  /// Loads and unloads, one after the other.
  Future<void> _loads = Future.value();

  /// Turns that began and are not over.
  final List<SpeechTurn> _turns = [];

  /// Clips that wait for their turn.
  final List<SpeechTurn> _waiting = [];

  /// Turns that wait for models, in order.
  final List<SpeechTurn> _claiming = [];

  /// Completes when one of them may have a reason to look again.
  Completer<void> _freed = Completer();

  /// Why it is not opened now; null when it may be.
  TinyasrUnavailable? _refusal;
  Timer? _refusing;

  Timer? _idle;
  bool _isDisposed = false;

  /// Whether it was disposed, and takes no more turns.
  bool get isDisposed => _isDisposed;

  /// Whether there is an engine, once that is known: after
  /// [checkAvailability] or the first use. One that
  /// [TinyasrUnavailable.mayOpenLater] is tried again at the next use.
  ValueListenable<TinyasrAvailability?> get availability => _availability;

  /// Finds out whether there is an engine, and which version. It starts it.
  Future<TinyasrAvailability> checkAvailability() async {
    _checkOpen();
    try {
      final opened = await _open();
      _rest();
      return opened.availability;
    } on TinyasrException catch (reason) {
      return _refusal ?? TinyasrUnavailable(reason.message, mayOpenLater: true);
    }
  }

  /// The version of the files it reads, for a `SpeechModelStore`; 0 where there
  /// is none on this device. Fails with a [TinyasrException] when it did not
  /// open this time.
  Future<int> version() async => switch (await checkAvailability()) {
    TinyasrAvailable(:final version) => version,
    TinyasrUnavailable(mayOpenLater: false) => 0,
    TinyasrUnavailable(:final reason) => throw TinyasrException(
      TinyasrFault.library,
      reason,
    ),
  };

  /// Takes a turn: live speech has it at once, a clip when it may.
  SpeechTurn turn(SpeechPriority priority) {
    _checkOpen();
    final turn = SpeechTurn._(this, priority);
    _idle?.cancel();
    switch (priority) {
      case SpeechPriority.live:
        _takeBack(SpeechTurnLoss.gaveWay, only: SpeechPriority.clip);
        _turns.add(turn.._begin());
      case SpeechPriority.clip:
        _waiting.add(turn);
        _goOn();
    }
    return turn;
  }

  /// Loads the models of [files] ahead, for speech that is about to begin.
  /// Does nothing while somebody has a turn, and never fails.
  Future<void> warm(SpeechModelSet files) async {
    _checkOpen();
    if (_turns.isNotEmpty || files.recogniser == null) return;
    try {
      await _oneByOne(() async {
        if (_turns.isEmpty && !_isDisposed) await _load(files);
      });
    } on Object catch (error, stackTrace) {
      _onError?.call(error, stackTrace);
    }
    _rest();
  }

  /// Ends every turn and lets everything go.
  Future<void> dispose() async {
    if (_isDisposed) return _closing;
    _isDisposed = true;
    _refusing?.cancel();
    _isHot?.removeListener(_goOn);
    _memoryWarning?.removeListener(_onMemoryWarning);
    for (final turn in [..._turns, ..._waiting]) {
      _takeBackOne(turn, SpeechTurnLoss.ended);
    }
    _unload();
    _availability.dispose();
    await _closing;
  }

  void _checkOpen() {
    if (_isDisposed) throw StateError('The engine is disposed.');
  }

  // --- Turns ------------------------------------------------------------------

  /// Gives the next clip its turn when it may have it.
  void _goOn() {
    if (_isDisposed) return;
    final waitsToCool = policy.clipsWaitForHeat && (_isHot?.value ?? false);
    if (_turns.isEmpty && _waiting.isNotEmpty && !waitsToCool) {
      _turns.add(_waiting.removeAt(0).._begin());
    }
    _rest();
  }

  void _takeBack(SpeechTurnLoss loss, {SpeechPriority? only}) {
    for (final turn in _turns.toList()) {
      if (only == null || turn.priority == only) _takeBackOne(turn, loss);
    }
  }

  void _takeBackOne(SpeechTurn turn, SpeechTurnLoss loss) {
    _turns.remove(turn);
    _waiting.remove(turn);
    turn._end(loss);
    _tellFreed();
  }

  /// What [turn] ended itself. Models that had to go went with the last one.
  void _onEnded(SpeechTurn turn) {
    _takeBackOne(turn, SpeechTurnLoss.ended);
    if (_turns.isEmpty && _unloadsAfterTurns) _unload();
    _goOn();
  }

  void _tellFreed() {
    _freed.complete();
    _freed = Completer();
  }

  // --- Memory -----------------------------------------------------------------

  bool _unloadsAfterTurns = false;

  void _onMemoryWarning() {
    if (!policy.unloadsOnMemoryWarning) return;
    _takeBack(SpeechTurnLoss.memory, only: SpeechPriority.clip);
    if (_turns.isEmpty) {
      _unload();
    } else {
      _unloadsAfterTurns = true;
    }
    _goOn();
  }

  /// Counts the time without a use.
  void _rest() {
    _idle?.cancel();
    final after = policy.unloadsAfter;
    if (_isDisposed || _turns.isNotEmpty || _opened == null || after == null) {
      return;
    }
    _idle = Timer(after, _unload);
  }

  /// Lets the whole engine go: in a page it is the only way to give memory
  /// back.
  void _unload() {
    _idle?.cancel();
    _unloadsAfterTurns = false;
    final opened = _opened;
    if (opened == null) return;
    _opened = null;
    final before = _closing;
    _closing = () async {
      await before;
      try {
        await (await opened).recognizer.close();
      } on TinyasrException {
        // It never opened.
      }
    }();
  }

  // --- The engine -------------------------------------------------------------

  Future<_Opened> _open() {
    if (_refusal case final refusal?) {
      return Future.error(_failureOf(refusal), StackTrace.current);
    }
    if (_opened case final opened?) return opened;
    final opened = _opened = _start();
    // Before anybody hears of the failure, so that the next use starts another.
    opened.then<void>(
      (_) {},
      onError: (_) {
        if (identical(_opened, opened)) _opened = null;
      },
    );
    return opened;
  }

  /// Fails with a [TinyasrException] alone, and [_refusal] has the answer then.
  Future<_Opened> _start() async {
    await _closing;
    if (_refusal case final refusal?) throw _failureOf(refusal);
    TinyasrRecognizer? recognizer;
    TinyasrAvailability answer;
    StackTrace? from;
    try {
      final processor = _processor ?? SpeechProcessor.current;
      final setup = policy.setupOn(processor);
      recognizer = _make(setup);
      answer = await recognizer.availability();
      if (answer case TinyasrAvailable(:final oneThreadBecause)) {
        if (!_isDisposed) _availability.value = answer;
        return _Opened(
          recognizer,
          answer,
          oneThreadBecause == null
              ? setup
              : policy.setupOn(processor, isOneThread: true),
        );
      }
      // No answer is no library that is missing.
      // ignore: avoid_catches_without_on_clauses
    } catch (error, stackTrace) {
      from = stackTrace;
      answer = TinyasrUnavailable('$error', mayOpenLater: true);
    }
    final refusal = answer as TinyasrUnavailable;
    final failure = _failureOf(refusal);
    _refuse(refusal);
    if (refusal.mayOpenLater) {
      _onError?.call(failure, from ?? StackTrace.current);
    }
    await recognizer?.close();
    throw failure;
  }

  void _refuse(TinyasrUnavailable refusal) {
    if (_isDisposed) return;
    _refusal = refusal;
    if (refusal.mayOpenLater) {
      _refusing = Timer(policy.opensAgainAfter, () => _refusal = null);
    }
    _availability.value = refusal;
  }

  static TinyasrException _failureOf(TinyasrUnavailable refusal) =>
      TinyasrException(TinyasrFault.library, refusal.reason);

  Future<T> _oneByOne<T>(Future<T> Function() work) {
    final done = _loads.then((_) => work());
    // The caller has the error; the next one does not depend on it.
    _loads = done.then<void>((_) {}, onError: (_) {});
    return done;
  }

  /// The engine broke down: everybody who uses it is told, and it is not used
  /// again.
  void _onCrashed(TinyasrException reason, StackTrace stackTrace) {
    _onError?.call(reason, stackTrace);
    _unload();
    _takeBack(SpeechTurnLoss.crashed);
    _goOn();
  }

  /// Does [work] for [turn], which may be over before it is done.
  Future<T> _for<T>(SpeechTurn turn, Future<T> Function() work) async {
    try {
      await turn.begun;
      turn._check();
      final result = await work();
      turn._check();
      return result;
    } on Object catch (reason, stackTrace) {
      // An engine that is closed under the work has words of its own for it.
      turn._check();
      if (reason case TinyasrException(fault: TinyasrFault.crashed)) {
        _onCrashed(reason, stackTrace);
        turn._check();
      }
      rethrow;
    }
  }

  // --- Models -----------------------------------------------------------------

  /// The engine with the models of [files], which are [turn]'s from now on.
  Future<_Opened> _claim(SpeechTurn turn, SpeechModelSet files) async {
    if (!turn._uses(files)) {
      await turn._letGo();
      _tellFreed();
      _claiming.add(turn);
      try {
        // In the order they came, so that nobody is passed over for ever.
        while (!identical(_claiming.first, turn) ||
            _turns.any(
              (other) => other._claimed != null && !other._uses(files),
            )) {
          turn._check();
          await _freed.future;
        }
        turn._check();
        turn._claimed = files;
      } finally {
        _claiming.remove(turn);
        _tellFreed();
      }
    }
    try {
      return await _oneByOne(() async {
        turn._check();
        return _load(files);
      });
    } on Object {
      turn._claimed = null;
      _tellFreed();
      rethrow;
    }
  }

  /// Makes the models of [files] the ones in memory. One at a time.
  Future<_Opened> _load(SpeechModelSet files) async {
    final opened = await _open();
    final loaded = opened.loaded;
    // A paragraph model that came since waits until nobody uses the others.
    if (loaded != null &&
        loaded.files.isFor(files) &&
        (loaded.files.paragraphs == files.paragraphs ||
            _turns.any((turn) => turn._runs.isNotEmpty))) {
      return opened;
    }
    opened.loaded = null;
    await loaded?.models.unload();
    opened.loaded = (
      files: files,
      models: await _loadModels(opened.recognizer, files),
    );
    return opened;
  }

  Future<TinyasrLoadedModels> _loadModels(
    TinyasrRecognizer recognizer,
    SpeechModelSet files,
  ) async {
    final SpeechModelSet(recogniser: model, :detector, :paragraphs) = files;
    try {
      return await recognizer.loadModels(
        recognizer: await _dataOf(model!, TinyasrFault.recognizer),
        voiceDetector: await _dataOf(detector, TinyasrFault.voiceDetector),
        paragraphs: paragraphs == null
            ? null
            : await _dataOf(paragraphs, TinyasrFault.paragraphs),
      );
    } on TinyasrException catch (reason, stackTrace) {
      await _onRefused(reason, stackTrace, files);
      if (reason.fault != TinyasrFault.paragraphs) rethrow;
      // A text without paragraphs is better than none.
      return _loadModels(
        recognizer,
        SpeechModelSet(recogniser: model, detector: detector),
      );
    }
  }

  /// What [speech] is spoken in; null without an identifier that works.
  Future<LanguageShares?> _identify(
    SpeechTurn turn,
    SpeechModelSet files,
    Float32List speech,
    Iterable<SpokenLanguage>? candidates,
  ) async {
    final file = files.identifier;
    final codes = candidates?.map((language) => language.base.tag).toList();
    if (file == null || (codes?.isEmpty ?? false)) return null;
    final identifier = await _oneByOne(() async {
      turn._check();
      final opened = await _open();
      if (opened.identifier case (:final sha256, :final identifier)?
          when sha256 == file.sha256) {
        return identifier;
      }
      await opened.identifier?.identifier.unload();
      opened.identifier = null;
      try {
        final identifier = await opened.recognizer.loadIdentifier(
          model: await _dataOf(file, TinyasrFault.identifier),
          voiceDetector: await _dataOf(
            files.detector,
            TinyasrFault.voiceDetector,
          ),
        );
        opened.identifier = (sha256: file.sha256, identifier: identifier);
        return identifier;
      } on TinyasrException catch (reason, stackTrace) {
        await _onRefused(reason, stackTrace, files);
        if (reason.fault == TinyasrFault.identifier) return null;
        rethrow;
      }
    });
    if (identifier == null) return null;
    final shares = await identifier.sharesOf(speech, candidates: codes);
    return LanguageShares(
      {
        for (final MapEntry(key: code, value: share) in shares.entries)
          if (code != _other && code != _noSpeech) SpokenLanguage(code): share,
      },
      other: shares[_other] ?? 0,
      noSpeech: shares[_noSpeech] ?? 0,
    );
  }

  /// What an identifier calls what is no language of its.
  static const String _other = 'other';
  static const String _noSpeech = 'nospeech';

  /// [file] as the engine reads it. In a browser there are only bytes.
  Future<TinyasrModelData> _dataOf(
    SpeechModelData file,
    TinyasrFault fault,
  ) async {
    if (file.path case final path?) return TinyasrModelData.file(path);
    try {
      return TinyasrModelData.bytes(await file.read());
      // It was deleted meanwhile, by another tab as well; each storage has its
      // own error for it.
      // ignore: avoid_catches_without_on_clauses
    } catch (error) {
      throw TinyasrException(fault, 'the file cannot be read: $error');
    }
  }

  /// Discards the file [reason] blames, if it blames one.
  Future<void> _onRefused(
    TinyasrException reason,
    StackTrace stackTrace,
    SpeechModelSet files,
  ) async {
    final file = switch (reason.fault) {
      TinyasrFault.recognizer => files.recogniser,
      TinyasrFault.voiceDetector => files.detector,
      TinyasrFault.identifier => files.identifier,
      TinyasrFault.paragraphs => files.paragraphs,
      TinyasrFault.library ||
      TinyasrFault.language ||
      TinyasrFault.sound ||
      TinyasrFault.memory ||
      TinyasrFault.crashed => null,
    };
    if (file == null) return;
    _onError?.call(reason, stackTrace);
    await _discard(file);
  }
}

/// The right to use the engine, from when it [begun] until somebody ends it.
///
/// What is asked of it waits for that. Once the turn is over, whatever waited
/// or is asked fails with a [SpeechTurnLost], and the events of what was being
/// heard close without a last one: look at [loss] then.
final class SpeechTurn {
  SpeechTurn._(this._engine, this.priority);

  final SpeechEngine _engine;

  /// For whom it is.
  final SpeechPriority priority;

  final Completer<void> _begun = Completer();
  final Completer<SpeechTurnLoss> _over = Completer();
  final Set<_Run> _runs = {};
  Future<void> _released = Future.value();
  SpeechModelSet? _claimed;
  SpeechTurnLoss? _loss;

  /// Whether it began, or is over without that.
  bool get hasBegun => _begun.isCompleted;

  /// Completes when it begins, or is over without that.
  Future<void> get begun => _begun.future;

  /// Why it is over; null while it is not.
  SpeechTurnLoss? get loss => _loss;

  /// Completes when it is over.
  Future<SpeechTurnLoss> get over => _over.future;

  /// How likely [speech] is in each language, or in each of [candidates]; null
  /// where it cannot be told: [files] have no identifier, or none that loads.
  ///
  /// It is speech alone, at the recogniser's rate, of which the first 30
  /// seconds count.
  Future<LanguageShares?> identify(
    SpeechModelSet files,
    Float32List speech, {
    Iterable<SpokenLanguage>? candidates,
  }) => _engine._for(
    this,
    () => _engine._identify(this, files, speech, candidates),
  );

  /// Hears a recording whose [sound] is at the recogniser's rate, in
  /// [language], a tag of the recogniser in [files].
  ///
  /// Completes once the models are loaded. Fails with a [TinyasrException]
  /// when they cannot be; a file that is to blame was discarded then.
  Future<TinyasrRun> hearClip(
    SpeechModelSet files, {
    required SpokenLanguage language,
    required Stream<Float32List> sound,
    SpeechContext context = const SpeechContext(),
  }) => _hear(
    files,
    (models, setup) => models.startFile(
      language: language.tag,
      sound: sound,
      beam: setup.effort.clipBeam,
      context: _engine.policy.contextOf(context),
    ),
  );

  /// Hears sound as it comes, otherwise as [hearClip].
  ///
  /// A turn that asks for another recogniser than before gives up what it was
  /// hearing with that one. While other live speech uses another one, this
  /// waits until that is over: end a turn in a pause, and take one again after
  /// it.
  Future<TinyasrLiveRun> hearLive(
    SpeechModelSet files, {
    required SpokenLanguage language,
    SpeechContext context = const SpeechContext(),
  }) => _hear(
    files,
    (models, setup) => models.startLive(
      language: language.tag,
      beam: setup.effort.liveBeam,
      lowCpu: setup.effort.isLowCpu,
      context: _engine.policy.contextOf(context),
    ),
  );

  Future<_Run> _hear(
    SpeechModelSet files,
    TinyasrRun Function(TinyasrLoadedModels models, SpeechEngineSetup setup)
    start,
  ) => _engine._for(this, () async {
    final opened = await _engine._claim(this, files);
    _check();
    final run = _Run(this, start(opened.loaded!.models, opened.setup));
    _runs.add(run);
    return run;
  });

  /// Gives it back, whatever it was doing. Completes when the engine has let
  /// go of that.
  Future<void> end() {
    if (_loss == null) _engine._onEnded(this);
    return _released;
  }

  bool _uses(SpeechModelSet files) => _claimed?.isFor(files) ?? false;

  void _begin() => _begun.complete();

  void _check() {
    if (_loss case final loss?) throw SpeechTurnLost(loss);
  }

  void _end(SpeechTurnLoss loss) {
    _loss = loss;
    _released = _letGo();
    if (!_begun.isCompleted) _begun.complete();
    _over.complete(loss);
  }

  /// Ends what it hears and gives up its models.
  Future<void> _letGo() {
    _claimed = null;
    final runs = _runs.toList();
    _runs.clear();
    return [for (final run in runs) run.cancel()].wait;
  }
}

/// A run that belongs to a turn. A breakdown of the engine is the turn's to
/// tell, not its.
final class _Run implements TinyasrLiveRun {
  _Run(this._turn, this._run);

  final SpeechTurn _turn;
  final TinyasrRun _run;

  @override
  late final Stream<TinyasrEvent> events = _run.events.transform(
    StreamTransformer.fromHandlers(
      handleData: (event, out) {
        if (event case TinyasrFailed(
          reason: TinyasrException(fault: TinyasrFault.crashed) && final reason,
        )) {
          // Unless it is over, and with it what broke down.
          if (_turn._loss == null) {
            _turn._engine._onCrashed(reason, StackTrace.current);
          }
          return;
        }
        if (event is TinyasrDone || event is TinyasrFailed) {
          _turn._runs.remove(this);
        }
        out.add(event);
      },
    ),
  );

  @override
  void add(Float32List samples) => (_run as TinyasrLiveRun).add(samples);

  @override
  void finish() => (_run as TinyasrLiveRun).finish();

  @override
  Future<void> cancel() {
    _turn._runs.remove(this);
    return _run.cancel();
  }
}

extension on SpeechModelSet {
  /// Whether who wants [files] can use the recogniser of these.
  bool isFor(SpeechModelSet files) =>
      files.recogniser == recogniser && files.detector == detector;
}

/// A recogniser that started, and what it has in memory.
final class _Opened {
  _Opened(this.recognizer, this.availability, this.setup);

  final TinyasrRecognizer recognizer;
  final TinyasrAvailability availability;
  final SpeechEngineSetup setup;

  ({SpeechModelSet files, TinyasrLoadedModels models})? loaded;
  ({SpeechFileHash sha256, TinyasrLoadedIdentifier identifier})? identifier;
}

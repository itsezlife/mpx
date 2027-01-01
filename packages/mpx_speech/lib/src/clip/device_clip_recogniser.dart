import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/src/clip/clip_hearing_policy.dart';
import 'package:mpx_speech/src/clip/clip_reader.dart';
import 'package:mpx_speech/src/clip/clip_words.dart';
import 'package:mpx_speech/src/engine/speech_engine.dart';
import 'package:mpx_speech/src/language/speech_language_rules.dart';
import 'package:mpx_speech/src/language/speech_router.dart';
import 'package:mpx_speech/src/models/speech_model_delivery.dart';
import 'package:mpx_speech/src/models/speech_model_store.dart';
import 'package:mpx_speech/src/sound/speech_resampler.dart';
import 'package:tinyasr/tinyasr.dart';

/// Writes recordings down on the device, with the app's [SpeechEngine] and the
/// models of a [SpeechModelStore].
///
/// - One recording is heard at a time, in the order they were asked for. Who
///   asks for one that is asked for already gets the same hearing.
/// - Live speech interrupts it. It is the first to go on after it, from its
///   beginning.
/// - A hearing goes on while somebody listens to it: a host that wants it to
///   outlive a screen listens from above that screen.
/// - The language is told from the sound unless it is given. A model that is
///   missing is fetched if the store's policy lets it, or the
///   [ClipHearingPolicy] counts the request as one for the model.
/// - Without an engine on the device every recording is refused. One that only
///   did not open is a failure of the recording that asked, and the next one
///   tries it again.
final class DeviceClipRecogniser implements ClipRecogniser {
  /// Creates it. [codec] reads Ogg/Opus and [sounds] every other file; what
  /// neither reads is refused.
  ///
  /// [candidates] are the languages the person is likely to speak, likeliest
  /// first, for a recording whose language cannot be told. [onError] hears what
  /// went wrong, for a log.
  DeviceClipRecogniser({
    required SpeechEngine engine,
    required SpeechModelStore models,
    OggOpusCodec? codec,
    ClipSounds? sounds,
    List<SpokenLanguage> Function()? candidates,
    SpeechLanguageRules rules = const SpeechLanguageRules(),
    ClipHearingPolicy policy = const ClipHearingPolicy(),
    void Function(Object error, StackTrace stackTrace)? onError,
  }) : _engine = engine,
       _models = models,
       _readers = ClipReaders(codec: codec, sounds: sounds),
       _candidates = candidates,
       _rules = rules,
       _policy = policy,
       _onError = onError {
    _isMissing = ValueNotifier(_isMissingNow);
    engine.availability.addListener(_look);
    models.state.addListener(_look);
  }

  final SpeechEngine _engine;
  final SpeechModelStore _models;
  final ClipReaders _readers;
  final List<SpokenLanguage> Function()? _candidates;
  final SpeechLanguageRules _rules;
  final ClipHearingPolicy _policy;
  final void Function(Object error, StackTrace stackTrace)? _onError;

  late final ValueNotifier<bool> _isMissing;

  /// What is heard, then what waits.
  final List<_Job> _jobs = [];
  Future<void>? _working;
  bool _isDisposed = false;

  bool get _isMissingNow =>
      switch (_engine.availability.value) {
        TinyasrUnavailable(:final mayOpenLater) => !mayOpenLater,
        TinyasrAvailable() || null => false,
      } ||
      _models.state.value.listing == SpeechModelsListing.unavailable;

  void _look() => _isMissing.value = _isMissingNow;

  @override
  Listenable get refusals => _isMissing;

  @override
  SpeechFailure? refusalOf(SpokenClip clip) {
    if (_isDisposed || _isMissing.value) {
      return const SpeechFailure.unavailable();
    }
    if (!_readers.supports(clip.mimeType)) {
      return const SpeechFailure.soundNotSupported();
    }
    return _isTooLong(clip.duration) ? _tooLong : null;
  }

  bool _isTooLong(Duration? duration) {
    final longest = _engine.policy.longestClip;
    return duration != null && longest != null && duration > longest;
  }

  SpeechFailure get _tooLong =>
      SpeechFailure.tooLong(_engine.policy.longestClip);

  @override
  Stream<ClipHearing> hear(SpokenClip clip, {SpokenLanguage? language}) {
    late final StreamController<ClipHearing> out;
    _Job? job;
    return (out = StreamController(
      onListen: () {
        if (refusalOf(clip) case final reason?) {
          out.add(ClipHearing.failed(reason));
          unawaited(out.close());
          return;
        }
        var joined = _jobs
            .where((job) => job.isFor(clip, language))
            .firstOrNull;
        if (joined == null) _jobs.add(joined = _Job(clip, language));
        job = joined..join(out);
        _working ??= _work();
      },
      onCancel: () {
        if (job case final job? when job.leave(out)) {
          // What is being heard leaves the queue when it has stopped.
          if (!identical(_jobs.firstOrNull, job)) _jobs.remove(job);
          job.letGo();
        }
      },
    )).stream;
  }

  /// Ends every hearing as [SpeechFailure.unavailable]. The engine and the
  /// models are the caller's.
  Future<void> dispose() async {
    if (_isDisposed) return _working;
    _isDisposed = true;
    _engine.availability.removeListener(_look);
    _models.state.removeListener(_look);
    _jobs.firstOrNull?.letGo();
    await _working;
    _isMissing.dispose();
  }

  Future<void> _work() async {
    while (_jobs.isNotEmpty) {
      final job = _jobs.first;
      final last = await _hear(job);
      _jobs.remove(job);
      job.end(last);
    }
    // At once: who hears the last event may ask for the next already.
    _working = null;
  }

  /// The last event of [job]. Never fails.
  Future<ClipHearing> _hear(_Job job) async {
    ClipFile? file;
    var crashes = 0;
    var hasRefusedFile = false;
    try {
      if (refusalOf(job.clip) case final reason?) throw _NotHeard(reason);
      // First: what there are models for depends on the engine.
      await job.until(_engine.version());
      if (refusalOf(job.clip) case final reason?) throw _NotHeard(reason);
      file = await _fileOf(job);
      while (true) {
        try {
          return ClipHearing.heard(await _Attempt(this, job, file).run());
        } on SpeechTurnLost catch (lost) {
          job.check();
          switch (lost.loss) {
            case SpeechTurnLoss.gaveWay:
              break;
            case SpeechTurnLoss.crashed:
              if (crashes++ >= _engine.policy.retriesAfterCrash) rethrow;
            case SpeechTurnLoss.memory:
              rethrow;
            case SpeechTurnLoss.ended:
              throw const _NotHeard(SpeechFailure.unavailable());
          }
          job.tell(const ClipHearing.waiting());
        } on TinyasrException catch (reason) {
          // The file is discarded by now: it may have been only damaged.
          final isFile =
              reason.fault == TinyasrFault.recognizer ||
              reason.fault == TinyasrFault.voiceDetector;
          if (!isFile || hasRefusedFile) rethrow;
          hasRefusedFile = true;
        }
      }
    } on Object catch (error, stackTrace) {
      if (_isDisposed) {
        return const ClipHearing.failed(SpeechFailure.unavailable());
      }
      final reason = switch (error) {
        _NotHeard(:final reason) => reason,
        ClipSoundFailed(code: ClipSoundFailed.unsupported) =>
          const SpeechFailure.soundNotSupported(),
        ClipSoundFailed(code: ClipSoundFailed.noSound) =>
          const SpeechFailure.noSpeech(),
        TinyasrException(fault: TinyasrFault.library) when _isMissing.value =>
          const SpeechFailure.unavailable(),
        TinyasrException(fault: TinyasrFault.language) =>
          SpeechFailure.languageNotSupported(job.route?.language),
        _ => SpeechFailure.failed(error),
      };
      if (error is! _NotHeard && error is! _LetGo) {
        _onError?.call(error, stackTrace);
      }
      return ClipHearing.failed(reason);
    } finally {
      await _release(file);
    }
  }

  Future<ClipFile> _fileOf(_Job job) async {
    ClipFile? taken;
    try {
      final opening = job.clip.open();
      try {
        return taken = await job.until(opening).timeout(_policy.waitsForFile);
      } finally {
        // One that comes too late is given back as well.
        if (taken == null) opening.then(_release).ignore();
      }
    } on _LetGo {
      rethrow;
    } on Object catch (error, stackTrace) {
      _onError?.call(error, stackTrace);
      throw const _NotHeard(SpeechFailure.unreachable());
    }
  }

  Future<void> _release(ClipFile? file) async {
    try {
      await file?.release();
    } on Object catch (error, stackTrace) {
      _onError?.call(error, stackTrace);
    }
  }

  // --- The language and its model ---------------------------------------------

  SpeechRouter get _router => SpeechRouter(
    catalogue: _models.catalogue,
    candidates: _candidates?.call() ?? const [],
    chosen: _models.state.value.chosen,
    variants: _models.variants,
    rules: _rules,
  );

  /// Waits until it is known which models there are, and asks once more when
  /// that is none.
  Future<void> _lookForModels(_Job job) async {
    if (_models.state.value.listing == SpeechModelsListing.looking ||
        _models.catalogue.entries.isEmpty) {
      await job.until(_models.lookAgain());
    }
  }

  /// Why nothing writes [language].
  SpeechFailure _unserved(SpokenLanguage? language) =>
      switch (_models.state.value.listing) {
        SpeechModelsListing.unavailable => const SpeechFailure.unavailable(),
        SpeechModelsListing.looking || SpeechModelsListing.failed =>
          SpeechFailure.noModel(language: language, fetchFailed: true),
        SpeechModelsListing.listed => SpeechFailure.languageNotSupported(
          language,
        ),
      };

  /// The files of [modelId], or those of the identifier. [onArriving] is called
  /// when they have to be fetched.
  Future<SpeechModelDelivery> _deliver(
    _Job job, {
    required void Function() onArriving,
    SpeechModelId? modelId,
    SpokenLanguage? language,
  }) async {
    final last = Completer<SpeechModelDelivery>();
    final listening = _models
        .deliver(modelId: modelId, isAsked: _policy.asksForModel)
        .listen((delivery) {
          if (delivery case SpeechModelDelivery$Arriving(:final download)) {
            onArriving();
            job.tell(ClipHearing.downloading(download, language: language));
          } else if (!last.isCompleted) {
            last.complete(delivery);
          }
        });
    try {
      return await job.until(
        modelId == null
            ? last.future.timeout(
                _policy.waitsForIdentifier,
                onTimeout: () => const SpeechModelDelivery.failed(
                  SpeechDeliveryFailure.didNotArrive,
                ),
              )
            : last.future,
      );
    } finally {
      unawaited(listening.cancel());
    }
  }
}

/// One go at hearing a recording, from its beginning.
final class _Attempt {
  _Attempt(this._owner, this._job, this._file);

  final DeviceClipRecogniser _owner;
  final _Job _job;
  final ClipFile _file;

  ClipReader? _reader;
  SpeechTurn? _turn;

  /// What was read to tell the language; it is heard from here.
  final List<Float32List> _head = [];

  /// How many samples were read.
  int _length = 0;

  /// What went wrong with the sound while it was being heard.
  Object? _broken;

  Future<HeardClip> run() async {
    try {
      final route = _job.route ??= await _choose();
      final files = await _filesOf(route);
      final turn = _turn ?? await _begin();
      _job.tell(const ClipHearing.hearing());
      await _open();
      final words = await _hear(turn, files, route.language);
      if (words.text.isEmpty) {
        throw const _NotHeard(SpeechFailure.noSpeech());
      }
      final revision = files.recogniser!.sha256;
      return HeardClip(
        text: words.text,
        language: route.language,
        writer: SpeechWriter(
          place: SpeechPlace.device,
          name: '${route.model.file.id}-${revision.substring(0, 8)}',
        ),
      );
    } finally {
      _job.rest();
      await _giveBack();
      await _reader?.close();
    }
  }

  /// Which model writes it, in which language.
  Future<SpeechRoute> _choose() async {
    await _owner._lookForModels(_job);
    if (_job.language case final language?) {
      return _owner._router.asked(language) ??
          (throw _NotHeard(_owner._unserved(language)));
    }
    final delivery = await _owner._deliver(_job, onArriving: () {});
    final turn = await _begin();
    _job.tell(const ClipHearing.hearing());
    await _open();
    final rules = _owner._rules;
    final most = _samplesIn(rules.clipSound);
    while (_length < most) {
      final piece = await _read();
      _job.check();
      if (turn.loss case final loss?) throw SpeechTurnLost(loss);
      if (piece == null) break;
      _head.add(piece);
    }
    final meter = _reader!.meter;
    final speech = meter.speech;
    final files = switch (delivery) {
      SpeechModelDelivery$Ready(:final files) => files,
      _ => null,
    };
    final shares = files == null || speech < rules.leastSpeech
        ? null
        : await turn.identify(
            files,
            meter.speechIn(_head, most: rules.mostSpeech),
          );
    return switch (_owner._router.clip(shares, speech: speech)) {
      ClipRoute$Found(:final route) => route,
      ClipRoute$Refused(
        failure: SpeechFailure$LanguageNotSupported(:final language),
      ) =>
        throw _NotHeard(_owner._unserved(language)),
      // Nothing was told, and there is no model to guess one for.
      ClipRoute$Refused(:final failure) => throw _NotHeard(
        _owner._models.state.value.listing == SpeechModelsListing.listed
            ? failure
            : _owner._unserved(null),
      ),
    };
  }

  Future<SpeechModelSet> _filesOf(SpeechRoute route) async {
    final language = route.language;
    final delivery = await _owner._deliver(
      _job,
      modelId: route.model.file.id,
      language: language,
      // Others may use the engine meanwhile.
      onArriving: () => unawaited(_giveBack()),
    );
    return switch (delivery) {
      SpeechModelDelivery$Ready(:final files) => files,
      SpeechModelDelivery$Failed(:final reason) => throw _NotHeard(
        switch (reason) {
          SpeechDeliveryFailure.unavailable =>
            const SpeechFailure.unavailable(),
          SpeechDeliveryFailure.notOffered =>
            SpeechFailure.languageNotSupported(language),
          SpeechDeliveryFailure.notAllowed => SpeechFailure.noModel(
            language: language,
          ),
          SpeechDeliveryFailure.didNotArrive => SpeechFailure.noModel(
            language: language,
            fetchFailed: true,
          ),
        },
      ),
      SpeechModelDelivery$Arriving() => throw StateError('It goes on.'),
    };
  }

  Future<SpeechTurn> _begin() async {
    _job.check();
    final turn = _turn = _job.turn = _owner._engine.turn(SpeechPriority.clip);
    if (!turn.hasBegun) _job.tell(const ClipHearing.waiting());
    await turn.begun;
    if (turn.loss case final loss?) throw SpeechTurnLost(loss);
    return turn;
  }

  Future<void> _giveBack() async {
    final turn = _turn;
    _turn = _job.turn = null;
    await turn?.end();
  }

  // --- The sound --------------------------------------------------------------

  Future<void> _open() async {
    if (_reader != null) return;
    final reader = _reader = await _owner._readers.open(
      _file,
      mimeType: _job.clip.mimeType,
      piece: _owner._policy.piece,
    );
    if (_owner._isTooLong(reader.duration)) throw _NotHeard(_owner._tooLong);
  }

  Future<Float32List?> _read() async {
    final piece = await _reader!.read();
    _length += piece?.length ?? 0;
    // Not every file says how long it is.
    final longest = _owner._engine.policy.longestClip;
    if (longest != null && _length > _samplesIn(longest)) {
      throw _NotHeard(_owner._tooLong);
    }
    return piece;
  }

  /// All of it, with the silence before. It never fails: what goes wrong ends
  /// the turn.
  Stream<Float32List> _sound() async* {
    yield Float32List(_samplesIn(_owner._policy.silenceBefore));
    yield* Stream.fromIterable(_head);
    try {
      for (var piece = await _read(); piece != null; piece = await _read()) {
        yield piece;
      }
    } on Object catch (error) {
      _broken = error;
      unawaited(_turn?.end());
    }
  }

  Future<ClipWords> _hear(
    SpeechTurn turn,
    SpeechModelSet files,
    SpokenLanguage language,
  ) async {
    final run = await turn.hearClip(
      files,
      language: language,
      sound: _sound(),
      context: _job.clip.context,
    );
    final words = ClipWords(before: _owner._policy.silenceBefore);
    var isDone = false;
    await for (final event in run.events) {
      if (words.add(event)) _job.write(words, every: _owner._policy.tellsEvery);
      if (event is TinyasrDone) isDone = true;
      if (event case TinyasrFailed(:final reason)) throw reason;
    }
    if (_broken case final error?) {
      // It is an exception of the sound's, or a limit.
      // ignore: only_throw_errors
      throw error;
    }
    if (!isDone) throw SpeechTurnLost(turn.loss ?? SpeechTurnLoss.ended);
    return words;
  }

  static int _samplesIn(Duration time) =>
      time.inMicroseconds *
      SpeechSound.sampleRate ~/
      Duration.microsecondsPerSecond;
}

/// A recording that was asked for, and everybody who asked.
final class _Job {
  _Job(this.clip, this.language);

  final SpokenClip clip;

  /// The language that was asked for.
  final SpokenLanguage? language;

  /// What writes it. It stays when the hearing begins anew.
  SpeechRoute? route;

  /// The turn it has or waits for.
  SpeechTurn? turn;

  final List<StreamController<ClipHearing>> _listeners = [];
  ClipHearing _state = const ClipHearing.waiting();
  final Completer<Never> _gone = Completer()..future.ignore();

  Timer? _resting;
  ClipWords? _unwritten;

  bool isFor(SpokenClip clip, SpokenLanguage? language) =>
      !_gone.isCompleted &&
      clip.key == this.clip.key &&
      language == this.language;

  void join(StreamController<ClipHearing> listener) {
    _listeners.add(listener);
    listener.add(_state);
  }

  /// Whether [listener] was the last one.
  bool leave(StreamController<ClipHearing> listener) =>
      _listeners.remove(listener) && _listeners.isEmpty;

  /// Nobody wants it any more.
  void letGo() {
    if (_gone.isCompleted) return;
    _gone.completeError(const _LetGo());
    unawaited(turn?.end());
  }

  /// Fails when nobody wants it.
  void check() {
    if (_gone.isCompleted) throw const _LetGo();
  }

  /// What [work] gives, unless nobody wants it before.
  Future<T> until<T>(Future<T> work) => Future.any([_gone.future, work]);

  void tell(ClipHearing state) {
    if (state == _state || _gone.isCompleted) return;
    _state = state;
    for (final listener in _listeners) {
      listener.add(state);
    }
  }

  /// Tells [words], at once or when the time since the last ones is over.
  void write(ClipWords words, {required Duration every}) {
    if (_resting != null) {
      _unwritten = words;
      return;
    }
    tell(ClipHearing.hearing(words.text));
    _resting = Timer(every, () {
      _resting = null;
      final words = _unwritten;
      _unwritten = null;
      if (words != null) write(words, every: every);
    });
  }

  /// Tells no more words.
  void rest() {
    _resting?.cancel();
    _resting = _unwritten = null;
  }

  void end(ClipHearing last) {
    for (final listener in _listeners.toList()) {
      listener.add(last);
      unawaited(listener.close());
    }
    _listeners.clear();
  }
}

/// It will not be heard.
final class _NotHeard implements Exception {
  const _NotHeard(this.reason);

  final SpeechFailure reason;
}

/// Nobody listens any more.
final class _LetGo implements Exception {
  const _LetGo();
}

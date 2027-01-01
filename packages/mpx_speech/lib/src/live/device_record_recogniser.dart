import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/src/engine/speech_engine.dart';
import 'package:mpx_speech/src/language/language_shares.dart';
import 'package:mpx_speech/src/language/language_watch.dart';
import 'package:mpx_speech/src/language/speech_candidates.dart';
import 'package:mpx_speech/src/language/speech_router.dart';
import 'package:mpx_speech/src/live/heard_sound.dart';
import 'package:mpx_speech/src/live/last_heard_language.dart';
import 'package:mpx_speech/src/live/live_speech_policy.dart';
import 'package:mpx_speech/src/live/live_writing.dart';
import 'package:mpx_speech/src/models/speech_model_delivery.dart';
import 'package:mpx_speech/src/models/speech_model_store.dart';
import 'package:mpx_speech/src/sound/speech_meter.dart';
import 'package:mpx_speech/src/sound/speech_resampler.dart';
import 'package:tinyasr/tinyasr.dart';

/// Writes live speech down on the device.
///
/// It starts at once in the likeliest language, asks the identifier which one
/// is really spoken, and writes everything anew in another one when that is
/// certain. Until the other one has words, the old text stays. What is missing
/// is fetched, as far as the [LiveSpeechPolicy] and the store let it.
final class DeviceRecordRecogniser implements RecordRecogniser {
  /// Writes with [engine] and the models of [models].
  ///
  /// [lastHeard] keeps the language from one speech to the next; a host that
  /// wants it kept longer than the app runs gives its own. [isKeyboardUp] says
  /// whether the keyboard is on the screen: then its language comes before the
  /// last one that was heard. [onError] hears what went wrong and why, for a
  /// log, also where the text goes on without it.
  DeviceRecordRecogniser({
    required SpeechEngine engine,
    required SpeechModelStore models,
    required this.policy,
    LastHeardLanguage? lastHeard,
    ValueGetter<bool>? isKeyboardUp,
    void Function(Object error, StackTrace stackTrace)? onError,
  }) : _engine = engine,
       _models = models,
       _lastHeard = lastHeard ?? LastHeardLanguage.inMemory(),
       _isKeyboardUp = isKeyboardUp,
       _onError = onError;

  final SpeechEngine _engine;
  final SpeechModelStore _models;
  final LastHeardLanguage _lastHeard;
  final ValueGetter<bool>? _isKeyboardUp;
  final void Function(Object error, StackTrace stackTrace)? _onError;

  /// How it is done here.
  final LiveSpeechPolicy policy;

  @override
  RecordListening listen(
    Object ownerKey, {
    List<SpokenLanguage> languages = const [],
  }) => _Listening(
    _engine,
    _models,
    policy,
    _lastHeard,
    SpeechCandidates.of(
      keyboards: languages,
      lastHeard: _lastHeard.language,
      isKeyboardUp: _isKeyboardUp?.call() ?? false,
    ),
    _onError,
  );
}

/// What was written before the language changed, and how to go on with it.
typedef _Before = ({
  SpeechRoute route,
  SpeechModelSet files,
  SpokenText text,
  List<SpokenWord> committed,
  int needsFrom,
});

final class _Listening implements RecordListening {
  _Listening(
    this._engine,
    this._models,
    this._policy,
    this._lastHeard,
    this._candidates,
    this._onError,
  ) : _watch = LanguageWatch(rules: _policy.language),
      _chosen = _models.state.value.chosen {
    _speech.value = LiveSpeech(languages: _languages);
    _models.state.addListener(_onModels);
    _warm();
  }

  final SpeechEngine _engine;
  final SpeechModelStore _models;
  final LiveSpeechPolicy _policy;
  final LastHeardLanguage _lastHeard;
  final List<SpokenLanguage> _candidates;
  final void Function(Object error, StackTrace stackTrace)? _onError;

  final _Speech _speech = _Speech();
  final LiveResampler _resampler = LiveResampler(
    sampleRate: OggOpusCodec.sampleRate,
  );
  final HeardSound _sound = HeardSound();
  final SpeechMeter _meter = SpeechMeter();

  bool _isWarm = false;
  bool _isBegun = false;
  bool _isOver = false;

  LanguageWatch _watch;
  SpokenLanguage? _picked;

  /// What the identifier was sure of.
  SpokenLanguage? _heard;

  _Identifier _identifier = const _Identifier.unasked();

  /// How much speech there was when it was last asked at an end.
  Duration? _askedAtEnd;

  /// How much sound there was when the watch was last asked.
  int _lookedAt = 0;

  LiveWriting? _writing;
  SpeechModelSet? _files;

  /// Shown until [_writing] has a word of its own.
  _Before? _before;

  /// What to go on in.
  _Target _target = const _Target.none();

  /// What a person asked for and had to be fetched, until it has a word: what
  /// was written in another language is not shown meanwhile.
  SpeechRoute? _asked;

  /// The languages that were chosen when it was last looked.
  List<SpokenLanguage> _chosen;

  /// The models that did not work, and those that were fetched again.
  final Set<SpeechModelId> _refused = {};
  final Set<SpeechModelId> _again = {};

  /// How often the engine broke down since it got on, and where.
  int _crashes = 0;
  int _crashedAt = -1;

  @override
  ValueListenable<LiveSpeech> get speech => _speech;

  // --- What is asked ----------------------------------------------------------

  @override
  void hear(Float32List block) {
    if (_isOver || _sound.isOver) return;
    final samples = _resampler.add(block);
    _sound.add(samples);
    _meter.addIntegers(samples);
    if (!_isBegun) return;
    _forgetOld();
    _writing?.goOn();
    if (_sound.end - _lookedAt >= _samplesOf(_policy.language.looksEvery)) {
      _look();
    }
  }

  @override
  void begin() {
    if (_isOver || _isBegun) return;
    _isBegun = true;
    _tell();
    if (_models.state.value.listing == SpeechModelsListing.failed) {
      unawaited(_models.lookAgain().then((_) => _route()));
    } else {
      _route();
    }
    _look();
  }

  @override
  void pause() {
    if (_isOver || _sound.isOver) return;
    _sound.pause();
    _writing?.goOn();
    _lookAtEnd();
  }

  @override
  void pickLanguage(SpokenLanguage? language) {
    if (_isOver) return;
    if (language == null) {
      if (_picked == null && _onlyOne == null) return;
      _picked = _asked = null;
      _keep(const []);
      _listenAnew();
      if (_isBegun && _target.missing != null) _route();
      _look();
    } else {
      final isListed =
          _models.state.value.listing != SpeechModelsListing.looking;
      if (isListed && _models.catalogue.best(language) == null) return;
      _picked = language;
      _keep([language]);
      _refused.clear();
      _again.clear();
      if (_isBegun) _route();
    }
    _tell();
    _mayFinish();
  }

  /// Makes [languages] what the person chose, if a pick is kept.
  void _keep(List<SpokenLanguage> languages) {
    final models = _models.state.value;
    if (!_policy.keepsPicked ||
        languages.any((language) => models.entryOf(language) == null)) {
      return;
    }
    // What is told of it is no news here.
    _chosen = languages;
    _models.choose(languages);
  }

  /// Forgets which language was heard.
  void _listenAnew() {
    _watch = LanguageWatch(rules: _policy.language);
    _askedAtEnd = null;
    _heard = null;
  }

  /// Takes what was chosen in the settings meanwhile, in place of what was
  /// picked before: what is written goes on if it is among them.
  void _onChosen(List<SpokenLanguage> chosen) {
    _chosen = chosen;
    _picked = null;
    _listenAnew();
    _refused.clear();
    _again.clear();
    if (!_isBegun) return;
    final current = _target.route ?? _writing?.route;
    if (current == null ||
        chosen.isNotEmpty && !chosen.any(current.language.isSameBase)) {
      _route();
    }
  }

  @override
  void end() {
    if (_isOver || _sound.isOver) return;
    _sound.isOver = true;
    if (!_isBegun) return _finish(const LiveSpeechStage.done());
    _writing?.goOn();
    _lookAtEnd();
    _mayFinish();
  }

  @override
  void letGo() {
    if (!_isOver) _close();
  }

  // --- The language -----------------------------------------------------------

  SpeechRouter get _router => SpeechRouter(
    catalogue: _models.catalogue,
    candidates: _candidates,
    chosen: switch (_picked) {
      final picked? => [picked],
      null => _models.state.value.chosen,
    },
    variants: _models.variants,
    rules: _policy.language,
  );

  /// Whether a model for [language] may be fetched without a person asking.
  bool _mayFetch(SpokenLanguage language) =>
      _policy.fetchesForLikely ||
      [
        ?_picked,
        ?_heard,
        ?_lastHeard.language,
        ..._models.state.value.chosen,
      ].any(language.isSameBase);

  /// Chooses what to start in, or to go on in when a person picked it.
  void _route() {
    if (_isOver) return;
    final listing = _models.state.value.listing;
    final router = _router;
    if (listing == SpeechModelsListing.looking) {
      // Only what is here is known: it starts if it is for what is wanted.
      final route = router.start(mayFetch: (_) => false);
      final wanted = [?_picked, ...router.chosen, ..._candidates];
      if (route == null || !wanted.any(route.language.isSameBase)) return;
      return _goTo(route);
    }
    final picked = _picked;
    if (picked != null && _models.catalogue.best(picked) == null) {
      _picked = null;
      return _route();
    }
    if (router.start(mayFetch: _mayFetch) case final route?) {
      return _goTo(route);
    }
    if (router.start() case final route?) return _wait(route);
    _fail(
      listing == SpeechModelsListing.unavailable
          ? const SpeechFailure.unavailable()
          : SpeechFailure.noModel(
              language: _candidates.firstOrNull,
              fetchFailed: true,
            ),
    );
  }

  /// The identifier is sure that [language] is spoken.
  void _onHeard(SpokenLanguage language) {
    final current = _target.route ?? _writing?.route;
    if (_isBesideEnglish(language, current)) return;
    _heard = _lastHeard.language = language.base;
    final route = _router.switchTo(language, current: current?.model.file.id);
    if (route == null || _refused.contains(route.model.file.id)) return;
    _goTo(route);
  }

  /// Whether [language] is English that somebody says in between, and
  /// [current] writes it too.
  bool _isBesideEnglish(SpokenLanguage language, SpeechRoute? current) {
    const english = SpokenLanguage('en');
    final heard = _heard;
    return _policy.language.keepsWithEnglish &&
        language.isSameBase(english) &&
        heard != null &&
        !heard.isSameBase(english) &&
        current != null &&
        current.language.isSameBase(heard) &&
        current.model.serves(english);
  }

  /// Asks the identifier when it is time.
  void _look() {
    if (!_listensForLanguage) return;
    final identifier = _findIdentifier();
    if (identifier == null) return;
    _lookedAt = _sound.end;
    final speech = _watch.confirmed == null ? _speechHeard : _meter.speech;
    final isDue = _watch.isDue(
      sound: _durationOf(_sound.end),
      speech: speech,
      isWriting: _writing?.hasWords ?? false,
    );
    if (isDue) unawaited(_identify(identifier, speech));
  }

  /// Asks it a last time in a pause, where less has to do.
  void _lookAtEnd() {
    if (!_listensForLanguage || _identifier is _Identifier$Asked) return;
    final speech = _speechHeard;
    if (_askedAtEnd == speech) return;
    final isDue = _watch.isDueAtEnd(speech: speech);
    if (isDue ? _findIdentifier() : null case final identifier?) {
      _askedAtEnd = speech;
      unawaited(_identify(identifier, speech, isAtEnd: true));
    } else if (_watch.confirmed == null) {
      if (_watch.atEnd(speech: speech) case final heard?) _onHeard(heard);
    }
  }

  /// Also where there is one candidate alone, if only hearing it lets its
  /// model be fetched.
  bool get _listensForLanguage =>
      _isBegun &&
      !_isOver &&
      _picked == null &&
      (_router.isTold || _target.missing != null && _router.audible.isNotEmpty);

  /// The files of an identifier that is free to be asked. Fetches it when it is
  /// not here.
  SpeechModelSet? _findIdentifier() {
    final identifier = _identifier;
    if (identifier is _Identifier$Asked) return null;
    if (_models.filesOf(null) case final files?) {
      _setIdentifier(_Identifier.here(files));
      return files;
    }
    switch (identifier) {
      case _Identifier$Here(:final files):
        return files;
      case _Identifier$Unasked():
        _fetchIdentifier();
      case _Identifier$Coming() || _Identifier$Failed() || _Identifier$Asked():
        break;
    }
    return null;
  }

  void _fetchIdentifier() {
    // First: what it begins is told at once, and leads here again.
    final coming = _Identifier$Coming();
    _setIdentifier(coming);
    coming.comes = _models.deliver().listen((delivery) {
      if (_isOver || !identical(coming, _identifier)) return;
      switch (delivery) {
        case SpeechModelDelivery$Arriving():
          break;
        case SpeechModelDelivery$Ready(:final files):
          _setIdentifier(_Identifier.here(files));
          _sound.isOver ? _lookAtEnd() : _look();
          _mayFinish();
        case SpeechModelDelivery$Failed():
          // The language stays what it is.
          _setIdentifier(const _Identifier.failed());
          _mayFinish();
      }
    });
    if (!identical(coming, _identifier)) coming.cancel();
  }

  void _setIdentifier(_Identifier next) {
    if (_identifier case final _Identifier$Coming coming) coming.cancel();
    _identifier = next;
  }

  Future<void> _identify(
    SpeechModelSet files,
    Duration speech, {
    bool isAtEnd = false,
  }) async {
    _setIdentifier(_Identifier.asked(files));
    final watch = _watch;
    LanguageShares? shares;
    SpeechTurn? turn;
    try {
      turn = _engine.turn(SpeechPriority.live);
      shares = await turn.identify(
        files,
        watch.confirmed == null
            ? _sound.readAll(_meter.spans, most: _samplesOf(speech))
            : _sound.readAll(
                _lastOf(
                  _meter.spans,
                  _samplesOf(_policy.language.recentSpeech),
                ),
              ),
        candidates: _router.audible,
      );
      // The text goes on without it, and whoever writes it hears of the
      // engine's end.
    } on Object catch (error, stackTrace) {
      _report(error, stackTrace);
    } finally {
      unawaited(turn?.end());
    }
    _setIdentifier(_Identifier.here(files));
    if (_isOver) return;
    if (identical(watch, _watch)) {
      final heard = isAtEnd
          ? watch.atEnd(speech: speech, shares: shares)
          : shares == null
          ? null
          : watch.judge(shares, speech: speech);
      if (heard != null) _onHeard(heard);
    }
    if (_isOver) return;
    _sound.isOver ? _lookAtEnd() : _look();
    _tell();
    _mayFinish();
  }

  /// The end of [spans], [most] samples of it.
  static List<SpeechSpan> _lastOf(List<SpeechSpan> spans, int most) {
    final last = <SpeechSpan>[];
    var left = most;
    for (final (:start, :end) in spans.reversed) {
      if (left <= 0) break;
      last.add((start: math.max(start, end - left), end: end));
      left -= end - start;
    }
    return last.reversed.toList();
  }

  // --- The model --------------------------------------------------------------

  /// Goes on in [route], once its model is here; with [isAgain] also when that
  /// is what it was written in.
  void _goTo(SpeechRoute route, {bool isAgain = false}) {
    final writing = _writing;
    if (writing != null && !isAgain && _isSame(writing.route, route)) {
      // It is what it writes already.
      _asked = null;
      _setTarget(const _Target.none());
      return _tell();
    }
    final target = _target;
    if (target is _Target$Coming && _isSame(target.route, route)) return;
    final coming = _Target$Coming(route, missing: target.missing);
    _setTarget(coming);
    coming.comes = _models
        .deliver(
          modelId: route.model.file.id,
          isAsked: _picked?.isSameBase(route.language) ?? false,
        )
        .listen((delivery) => _onDelivery(coming, delivery));
    if (!identical(coming, _target)) coming.cancel();
    _tell();
  }

  void _onDelivery(_Target$Coming coming, SpeechModelDelivery delivery) {
    if (_isOver || !identical(coming, _target)) return;
    final route = coming.route;
    switch (delivery) {
      case SpeechModelDelivery$Arriving(:final download):
        coming
          ..missing = null
          ..download = download;
        if ((_picked ?? _onlyOne)?.isSameBase(route.language) ?? false) {
          _asked = route;
        }
        _tell();
      case SpeechModelDelivery$Ready(:final files):
        _setTarget(const _Target.none());
        _write(route, files);
      case SpeechModelDelivery$Failed(reason: SpeechDeliveryFailure.notAllowed):
        _wait(route);
      case SpeechModelDelivery$Failed(
        reason: SpeechDeliveryFailure.unavailable,
      ):
        _setTarget(const _Target.none());
        _fail(const SpeechFailure.unavailable());
      case SpeechModelDelivery$Failed():
        _setTarget(const _Target.none());
        _refuse(
          route,
          SpeechFailure.noModel(
            language: route.language.base,
            fetchFailed: true,
          ),
        );
    }
  }

  void _setTarget(_Target next) {
    if (_target case final _Target$Coming coming) coming.cancel();
    _target = next;
  }

  /// Waits for a person to ask for the model of [route].
  void _wait(SpeechRoute route) {
    _setTarget(_Target.missing(route));
    _tell();
    _look();
    _mayFinish();
  }

  void _onModels() {
    if (_isOver) return;
    final chosen = _models.state.value.chosen;
    if (!listEquals(chosen, _chosen)) _onChosen(chosen);
    if (_isOver) return;
    if (!_isBegun) {
      _warm();
    } else if (_target.missing case final missing?) {
      final id = missing.model.file.id;
      final isComing = switch (_models.state.value.models
          .where((model) => model.id == id)
          .firstOrNull
          ?.status) {
        SpeechModelStatus$Ready() || SpeechModelStatus$Downloading() => true,
        _ => false,
      };
      if (isComing) {
        _goTo(missing);
      } else if (_writing == null) {
        // Another of the likely ones may have come.
        final route = _router.start(mayFetch: (_) => false);
        if (route != null) _goTo(route);
      }
    } else if (_writing == null && _target is _Target$None) {
      _route();
    }
    // Whether there is anything to tell apart depends on what there is.
    _sound.isOver ? _lookAtEnd() : _look();
    _tell();
  }

  /// Loads what it will likely start with, when it is here.
  void _warm() {
    if (_isWarm) return;
    final route = _router.start(mayFetch: (_) => false);
    if (route == null) return;
    final files = _models.filesOf(route.model.file.id);
    if (files == null) return;
    _isWarm = true;
    // An engine that is gone is told when somebody asks for the text.
    _engine.warm(files).ignore();
  }

  // --- The text ---------------------------------------------------------------

  /// Writes the whole sound in [route], as far as it is kept.
  void _write(SpeechRoute route, SpeechModelSet files) {
    final writing = _writing;
    if (writing != null && _isSame(writing.route, route)) {
      // Its model is here again.
      return _startWriting(
        route,
        files,
        from: writing.needsFrom,
        text: writing.committed,
      );
    }
    if (writing != null) {
      writing.stop();
      // One that has nothing of its own leaves what was there before it.
      if (writing.hasWords || _before == null) {
        _before = (
          route: writing.route,
          files: _files!,
          text: writing.text,
          committed: writing.committed,
          needsFrom: writing.needsFrom,
        );
      }
    }
    _startWriting(
      route,
      files,
      from: _sound.start,
      text: _notHeardAgain(
        _before?.text.committed ?? const SpokenText([]),
      ).words,
    );
  }

  void _startWriting(
    SpeechRoute route,
    SpeechModelSet files, {
    required int from,
    required List<SpokenWord> text,
  }) {
    _files = files;
    _crashes = 0;
    _crashedAt = -1;
    late final LiveWriting writing;
    writing = _writing = LiveWriting(
      engine: _engine,
      sound: _sound,
      meter: _meter,
      policy: _policy,
      route: route,
      files: files,
      from: from,
      text: text,
      onChange: () {
        if (!identical(writing, _writing)) return;
        if (writing.hasWords) {
          _before = null;
          if (_asked case final asked? when _isSame(asked, route)) {
            _asked = null;
          }
        }
        _tell();
        _mayFinish();
      },
      onLost: (reason, stackTrace) {
        _report(reason, stackTrace);
        if (identical(writing, _writing)) _onLost(writing, reason);
      },
    );
    writing.goOn();
    _tell();
    _mayFinish();
  }

  void _onLost(LiveWriting writing, Object reason) {
    final route = writing.route;
    switch (reason) {
      case _ when _engine.isDisposed:
      case SpeechTurnLost(loss: SpeechTurnLoss.ended):
        _fail(const SpeechFailure.unavailable());
      case TinyasrException(fault: TinyasrFault.library):
        // Whether this device has none, or it only did not open.
        _fail(switch (_engine.availability.value) {
          TinyasrUnavailable(mayOpenLater: false) =>
            const SpeechFailure.unavailable(),
          _ => SpeechFailure.failed(reason),
        });
      case SpeechTurnLost(loss: SpeechTurnLoss.crashed):
      case TinyasrException(fault: TinyasrFault.crashed):
        if (writing.needsFrom > _crashedAt) _crashes = 0;
        _crashedAt = writing.needsFrom;
        if (_crashes++ < _engine.policy.retriesAfterCrash) {
          writing.goOn();
          _tell();
        } else {
          _fail(SpeechFailure.failed(reason));
        }
      case TinyasrException(
        fault: TinyasrFault.recognizer || TinyasrFault.voiceDetector,
      ):
        // The engine threw the file away. Once it may be the file's fault
        // alone, or it was only gone.
        if (_again.add(route.model.file.id)) {
          writing.stop();
          _goTo(route, isAgain: true);
        } else {
          _refuse(
            route,
            SpeechFailure.noModel(
              language: route.language.base,
              fetchFailed: true,
            ),
          );
        }
      default:
        _refuse(route, SpeechFailure.failed(reason));
    }
  }

  /// [route] does not work. What was written before goes on, if anything was;
  /// otherwise it fails with [reason].
  void _refuse(SpeechRoute route, SpeechFailure reason) {
    _refused.add(route.model.file.id);
    switch (_target) {
      case final _Target$Coming coming:
        coming.missing = null;
      case _Target$Missing():
        _setTarget(const _Target.none());
      case _Target$None():
        break;
    }
    _heard = null;
    // A language nobody can have is not picked.
    _picked = _asked = null;
    if (_writing case final writing? when !_isSame(writing.route, route)) {
      _tell();
      return _mayFinish();
    }
    final before = _before;
    if (before == null) return _fail(reason);
    _writing?.stop();
    _before = null;
    _startWriting(
      before.route,
      before.files,
      from: before.needsFrom,
      text: before.committed,
    );
  }

  /// Forgets sound that was written down and is too old to be heard again.
  void _forgetOld() {
    final kept = _policy.kept;
    final writing = _writing;
    if (kept == null || writing == null) return;
    final until = [
      _sound.end - _samplesOf(kept),
      writing.needsFrom,
      ?_before?.needsFrom,
    ].reduce(math.min);
    // By the second: each time copies what is left of one.
    if (until - _sound.start >= SpeechSound.sampleRate) {
      _sound.forgetBefore(until);
    }
  }

  // --- The end ----------------------------------------------------------------

  void _mayFinish() {
    if (_isOver || !_sound.isOver || _identifier is _Identifier$Asked) return;
    final writing = _writing;
    if (writing == null && _meter.isSilent) {
      return _finish(const LiveSpeechStage.done());
    }
    // The next stage follows from what is fetched.
    final target = _target;
    if (target is _Target$Coming) return;
    if (writing == null && _waitsForIdentifier) return;
    if (target case _Target$Missing(route: final missing)) {
      return _fail(SpeechFailure.noModel(language: missing.language.base));
    }
    if (writing != null && writing.isCaughtUp) {
      _finish(const LiveSpeechStage.done());
    }
  }

  /// Whether the identifier is on its way, and could still let a model be
  /// fetched.
  bool get _waitsForIdentifier =>
      _target.missing != null && _identifier is _Identifier$Coming;

  /// Tells a log. What ended a turn the engine has told itself.
  void _report(Object error, StackTrace stackTrace) {
    if (error is SpeechTurnLost || _engine.isDisposed) return;
    _onError?.call(error, stackTrace);
  }

  void _fail(SpeechFailure reason) => _finish(LiveSpeechStage.failed(reason));

  void _finish(LiveSpeechStage stage) {
    if (_isOver) return;
    _asked = null;
    final last = _speechNow();
    _close();
    _speech.value = last.copyWith(text: last.text.committed, stage: stage);
  }

  void _close() {
    _isOver = true;
    _models.state.removeListener(_onModels);
    _setTarget(const _Target.none());
    _setIdentifier(const _Identifier.unasked());
    _writing?.stop();
    _sound.clear();
  }

  // --- What is told -----------------------------------------------------------

  void _tell() {
    if (!_isOver) _speech.tell(_speechNow(), isWaitedFor: _sound.isOver);
  }

  LiveSpeech _speechNow() {
    final writing = _writing;
    final text = switch (_before) {
      final before? => before.text.committed,
      null => writing?.text ?? const SpokenText([]),
    };
    return LiveSpeech(
      text: _asked == null ? text : _notHeardAgain(text.committed),
      stage: _stageNow(),
      language: _picked ?? _heard ?? _onlyOne,
      isLanguagePicked: (_picked ?? _onlyOne) != null,
      languages: _languages,
    );
  }

  /// The words of [text] whose sound is no longer kept.
  SpokenText _notHeardAgain(SpokenText text) {
    final start = _durationOf(_sound.start);
    return SpokenText([
      for (final word in text.words)
        if (word.end <= start) word,
    ]);
  }

  /// The language a person chose to speak, if it is one alone.
  SpokenLanguage? get _onlyOne => switch (_models.state.value.chosen) {
    [final chosen] => chosen,
    _ => null,
  };

  LiveSpeechStage _stageNow() {
    if (!_isBegun) return const LiveSpeechStage.kept();
    if (_target.missing case final missing?) {
      return LiveSpeechStage.needsModel(missing.language.base);
    }
    if (_target case _Target$Coming(:final download?)) {
      return LiveSpeechStage.downloading(download);
    }
    return _writing?.isHearing ?? false
        ? const LiveSpeechStage.listening()
        : const LiveSpeechStage.loading();
  }

  /// The likely ones first.
  List<SpokenLanguage> get _languages {
    final all = _models.catalogue.languages;
    final likely = [
      for (final candidate in _candidates)
        ?all.where(candidate.isSameBase).firstOrNull,
    ];
    return [
      ...likely,
      for (final language in all)
        if (!likely.contains(language)) language,
    ];
  }

  /// How much speech there was, as far as an identifier hears it.
  Duration get _speechHeard {
    final speech = _meter.speech;
    final most = _policy.language.mostSpeech;
    return speech > most ? most : speech;
  }

  static bool _isSame(SpeechRoute one, SpeechRoute other) =>
      one.model.file.id == other.model.file.id &&
      one.language == other.language;

  static int _samplesOf(Duration time) =>
      (time.inMicroseconds * SpeechSound.sampleRate / 1000000).round();

  static Duration _durationOf(int samples) =>
      Duration(microseconds: samples * 1000000 ~/ SpeechSound.sampleRate);
}

/// How the identifier stands.
sealed class _Identifier {
  const _Identifier();

  const factory _Identifier.unasked() = _Identifier$Unasked;
  const factory _Identifier.here(SpeechModelSet files) = _Identifier$Here;
  const factory _Identifier.asked(SpeechModelSet files) = _Identifier$Asked;
  const factory _Identifier.failed() = _Identifier$Failed;
}

/// Nobody needed it yet.
final class _Identifier$Unasked extends _Identifier {
  const _Identifier$Unasked();
}

/// It is on its way.
final class _Identifier$Coming extends _Identifier {
  StreamSubscription<SpeechModelDelivery>? comes;

  void cancel() => unawaited(comes?.cancel());
}

/// It can be asked.
final class _Identifier$Here extends _Identifier {
  const _Identifier$Here(this.files);

  final SpeechModelSet files;
}

/// It is asked which language this is.
final class _Identifier$Asked extends _Identifier {
  const _Identifier$Asked(this.files);

  final SpeechModelSet files;
}

/// It did not come.
final class _Identifier$Failed extends _Identifier {
  const _Identifier$Failed();
}

/// What the text goes on in, when that is not what it is written in.
sealed class _Target {
  const _Target();

  const factory _Target.none() = _Target$None;
  const factory _Target.missing(SpeechRoute route) = _Target$Missing;

  SpeechRoute? get route;

  /// What a person has to ask for.
  SpeechRoute? get missing;
}

final class _Target$None extends _Target {
  const _Target$None();

  @override
  SpeechRoute? get route => null;

  @override
  SpeechRoute? get missing => null;
}

/// Its model is being fetched or looked up.
final class _Target$Coming extends _Target {
  _Target$Coming(this.route, {this.missing});

  @override
  final SpeechRoute route;

  /// What was missing before, until something arrives.
  @override
  SpeechRoute? missing;

  StreamSubscription<SpeechModelDelivery>? comes;
  SpeechDownload? download;

  void cancel() => unawaited(comes?.cancel());
}

/// Its model is for a person to ask for.
final class _Target$Missing extends _Target {
  const _Target$Missing(this.route);

  @override
  final SpeechRoute route;

  @override
  SpeechRoute get missing => route;
}

/// Tells again, now and then, what has not changed while somebody waits for the
/// last words: a long silence is heard without a word, and is no standstill.
final class _Speech extends ValueNotifier<LiveSpeech> {
  _Speech() : super(const LiveSpeech());

  final Stopwatch _sinceTold = Stopwatch()..start();

  void tell(LiveSpeech next, {required bool isWaitedFor}) {
    if (next != value) {
      _sinceTold.reset();
      value = next;
    } else if (isWaitedFor && _sinceTold.elapsed.inSeconds >= 1) {
      _sinceTold.reset();
      notifyListeners();
    }
  }
}

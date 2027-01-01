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
  /// last one that was heard.
  DeviceRecordRecogniser({
    required SpeechEngine engine,
    required SpeechModelStore models,
    required this.policy,
    LastHeardLanguage? lastHeard,
    ValueGetter<bool>? isKeyboardUp,
  }) : _engine = engine,
       _models = models,
       _lastHeard = lastHeard ?? LastHeardLanguage.inMemory(),
       _isKeyboardUp = isKeyboardUp;

  final SpeechEngine _engine;
  final SpeechModelStore _models;
  final LastHeardLanguage _lastHeard;
  final ValueGetter<bool>? _isKeyboardUp;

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
  ) : _watch = LanguageWatch(rules: _policy.language) {
    _speech.value = LiveSpeech(languages: _languages);
    _models.state.addListener(_onModels);
    _warm();
  }

  final SpeechEngine _engine;
  final SpeechModelStore _models;
  final LiveSpeechPolicy _policy;
  final LastHeardLanguage _lastHeard;
  final List<SpokenLanguage> _candidates;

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

  /// The files the identifier needs, once they are here.
  SpeechModelSet? _identifier;
  StreamSubscription<SpeechModelDelivery>? _identifierComes;
  bool _identifierIsAsked = false;
  bool _identifierFailed = false;
  bool _isIdentifying = false;

  /// How much speech there was when it was last asked at an end.
  Duration? _askedAtEnd;

  /// How much sound there was when the watch was last asked.
  int _lookedAt = 0;

  LiveWriting? _writing;
  SpeechModelSet? _files;

  /// Shown until [_writing] has a word of its own.
  _Before? _before;

  /// What is being fetched to go on in, and how far it is.
  SpeechRoute? _next;
  StreamSubscription<SpeechModelDelivery>? _nextComes;
  SpeechDownload? _download;

  /// What a person has to ask for.
  SpeechRoute? _missing;

  /// The models that did not work, and those that were fetched again.
  final Set<String> _refused = {};
  final Set<String> _again = {};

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
      if (_picked == null) return;
      _picked = null;
      _watch = LanguageWatch(rules: _policy.language);
      _askedAtEnd = null;
      _heard = null;
      if (_isBegun && _missing != null) _route();
      _look();
    } else {
      final isListed =
          _models.state.value.listing != SpeechModelsListing.looking;
      if (isListed && _models.catalogue.best(language) == null) return;
      _picked = language;
      _refused.clear();
      _again.clear();
      if (_isBegun) _route();
    }
    _tell();
    _mayFinish();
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
    _heard = _lastHeard.language = language.base;
    final current = _next ?? _missing ?? _writing?.route;
    final route = _router.switchTo(language, current: current?.model.file.id);
    if (route == null || _refused.contains(route.model.file.id)) return;
    _goTo(route);
  }

  /// Asks the identifier when it is time.
  void _look() {
    if (!_listensForLanguage || !_hasIdentifier() || _isIdentifying) return;
    _lookedAt = _sound.end;
    final speech = _speechHeard;
    final isDue = _watch.isDue(
      sound: _durationOf(_sound.end),
      speech: speech,
      isWriting: _writing?.hasWords ?? false,
    );
    if (isDue) unawaited(_identify(speech));
  }

  /// Asks it a last time in a pause, where less has to do.
  void _lookAtEnd() {
    if (!_listensForLanguage || _isIdentifying) return;
    final speech = _speechHeard;
    if (_askedAtEnd == speech) return;
    if (_watch.isDueAtEnd(speech: speech) && _hasIdentifier()) {
      _askedAtEnd = speech;
      unawaited(_identify(speech, isAtEnd: true));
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
      (_router.isTold || _missing != null && _router.audible.isNotEmpty);

  /// Whether the identifier is here; fetches it when it is not.
  bool _hasIdentifier() {
    _identifier = _models.filesOf(null) ?? _identifier;
    if (_identifier != null) return true;
    if (_identifierIsAsked) return false;
    // First: what it begins is told at once, and leads here again.
    _identifierIsAsked = true;
    _identifierComes = _models.deliver().listen((delivery) {
      if (_isOver) return;
      switch (delivery) {
        case SpeechModelDelivery$Arriving():
          break;
        case SpeechModelDelivery$Ready(:final files):
          _identifier = files;
          _sound.isOver ? _lookAtEnd() : _look();
          _mayFinish();
        case SpeechModelDelivery$Failed():
          // The language stays what it is.
          _identifierFailed = true;
          _mayFinish();
      }
    });
    return false;
  }

  Future<void> _identify(Duration speech, {bool isAtEnd = false}) async {
    _isIdentifying = true;
    final watch = _watch;
    LanguageShares? shares;
    SpeechTurn? turn;
    try {
      turn = _engine.turn(SpeechPriority.live);
      shares = await turn.identify(
        _identifier!,
        _sound.readAll(_meter.spans, most: _samplesOf(speech)),
        candidates: _router.audible,
      );
      // The text goes on without it, and whoever writes it hears of the
      // engine's end.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
    } finally {
      unawaited(turn?.end());
    }
    _isIdentifying = false;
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

  // --- The model --------------------------------------------------------------

  /// Goes on in [route], once its model is here; with [isAgain] also when that
  /// is what it was written in.
  void _goTo(SpeechRoute route, {bool isAgain = false}) {
    final writing = _writing;
    if (writing != null && !isAgain && _isSame(writing.route, route)) {
      // It is what it writes already.
      _dropNext();
      _missing = null;
      return _tell();
    }
    final next = _next;
    if (next != null && _isSame(next, route)) return;
    _dropNext();
    _next = route;
    _nextComes = _models
        .deliver(
          modelId: route.model.file.id,
          isAsked: _picked?.isSameBase(route.language) ?? false,
        )
        .listen((delivery) => _onDelivery(route, delivery));
    _tell();
  }

  void _onDelivery(SpeechRoute route, SpeechModelDelivery delivery) {
    if (_isOver || !identical(route, _next)) return;
    switch (delivery) {
      case SpeechModelDelivery$Arriving(:final download):
        _missing = null;
        _download = download;
        _tell();
      case SpeechModelDelivery$Ready(:final files):
        _missing = null;
        _dropNext();
        _write(route, files);
      case SpeechModelDelivery$Failed(reason: SpeechDeliveryFailure.notAllowed):
        _wait(route);
      case SpeechModelDelivery$Failed(
        reason: SpeechDeliveryFailure.unavailable,
      ):
        _dropNext();
        _fail(const SpeechFailure.unavailable());
      case SpeechModelDelivery$Failed():
        _dropNext();
        _refuse(
          route,
          SpeechFailure.noModel(
            language: route.language.base,
            fetchFailed: true,
          ),
        );
    }
  }

  void _dropNext() {
    unawaited(_nextComes?.cancel());
    _nextComes = null;
    _next = null;
    _download = null;
  }

  /// Waits for a person to ask for the model of [route].
  void _wait(SpeechRoute route) {
    _dropNext();
    _missing = route;
    _tell();
    _look();
    _mayFinish();
  }

  void _onModels() {
    if (_isOver) return;
    if (!_isBegun) {
      _warm();
    } else if (_missing case final missing?) {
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
    } else if (_writing == null && _next == null) {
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
    final start = _durationOf(_sound.start);
    _startWriting(
      route,
      files,
      from: _sound.start,
      text: [
        for (final word
            in _before?.text.committed.words ?? const <SpokenWord>[])
          if (word.end <= start) word,
      ],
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
        if (writing.hasWords) _before = null;
        _tell();
        _mayFinish();
      },
      onLost: (reason) {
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
      case StateError() || SpeechTurnLost(loss: SpeechTurnLoss.ended):
      case TinyasrException(fault: TinyasrFault.library):
        _fail(const SpeechFailure.unavailable());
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
    _missing = null;
    _heard = null;
    // A language nobody can have is not picked.
    _picked = null;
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
    if (_isOver || !_sound.isOver || _isIdentifying) return;
    final writing = _writing;
    if (writing == null && _meter.isSilent) {
      return _finish(const LiveSpeechStage.done());
    }
    // The next stage follows from what is fetched.
    if (_next != null) return;
    if (writing == null && _waitsForIdentifier) return;
    if (_missing case final missing?) {
      return _fail(SpeechFailure.noModel(language: missing.language.base));
    }
    if (writing != null && writing.isCaughtUp) {
      _finish(const LiveSpeechStage.done());
    }
  }

  /// Whether the identifier is on its way, and could still let a model be
  /// fetched.
  bool get _waitsForIdentifier =>
      _missing != null &&
      _identifierIsAsked &&
      _identifier == null &&
      !_identifierFailed;

  void _fail(SpeechFailure reason) => _finish(LiveSpeechStage.failed(reason));

  void _finish(LiveSpeechStage stage) {
    if (_isOver) return;
    final last = _speechNow();
    _close();
    _speech.value = last.copyWith(text: last.text.committed, stage: stage);
  }

  void _close() {
    _isOver = true;
    _models.state.removeListener(_onModels);
    _dropNext();
    unawaited(_identifierComes?.cancel());
    _writing?.stop();
    _sound.clear();
  }

  // --- What is told -----------------------------------------------------------

  void _tell() {
    if (!_isOver) _speech.tell(_speechNow(), isWaitedFor: _sound.isOver);
  }

  LiveSpeech _speechNow() {
    final writing = _writing;
    return LiveSpeech(
      text: switch (_before) {
        final before? => before.text.committed,
        null => writing?.text ?? const SpokenText([]),
      },
      stage: _stageNow(),
      language: _picked ?? _heard ?? _onlyOne,
      isLanguagePicked: _picked != null,
      languages: _languages,
    );
  }

  /// The language a person chose to speak, if it is one alone.
  SpokenLanguage? get _onlyOne => switch (_models.state.value.chosen) {
    [final chosen] => chosen,
    _ => null,
  };

  LiveSpeechStage _stageNow() {
    if (!_isBegun) return const LiveSpeechStage.kept();
    if (_missing case final missing?) {
      return LiveSpeechStage.needsModel(missing.language.base);
    }
    if (_download case final download?) {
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

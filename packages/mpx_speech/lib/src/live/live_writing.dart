import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/src/engine/speech_engine.dart';
import 'package:mpx_speech/src/language/speech_router.dart';
import 'package:mpx_speech/src/live/heard_sound.dart';
import 'package:mpx_speech/src/live/live_speech_policy.dart';
import 'package:mpx_speech/src/models/speech_model_delivery.dart';
import 'package:mpx_speech/src/sound/speech_meter.dart';
import 'package:mpx_speech/src/sound/speech_resampler.dart';
import 'package:tinyasr/tinyasr.dart';

/// Writes one sound down in one language, from a place in it to its end.
///
/// The engine hears it in runs, one after the other. A run ends at a break of
/// the sound, with its last words committed, and the next begins after it. In a
/// long silence a run is given up for a new one. The engine is held only while
/// there is something to hear.
final class LiveWriting {
  /// Writes what [_sound] has after [text], from [from] on. Nothing happens
  /// before [goOn].
  ///
  /// [onChange] is called for every change of [text], [isHearing] and
  /// [isCaughtUp]; [onLost] when the engine is gone or will not start, after
  /// which [goOn] tries again from the last word that is committed.
  LiveWriting({
    required SpeechEngine engine,
    required HeardSound sound,
    required SpeechMeter meter,
    required LiveSpeechPolicy policy,
    required this.route,
    required SpeechModelSet files,
    required VoidCallback onChange,
    required void Function(Object reason) onLost,
    List<SpokenWord> text = const [],
    int from = 0,
  }) : _engine = engine,
       _sound = sound,
       _meter = meter,
       _policy = policy,
       _files = files,
       _onChange = onChange,
       _onLost = onLost,
       _committed = [...text],
       _before = text.length,
       _from = from;

  final SpeechEngine _engine;
  final HeardSound _sound;
  final SpeechMeter _meter;
  final LiveSpeechPolicy _policy;
  final SpeechModelSet _files;
  final VoidCallback _onChange;
  final void Function(Object reason) _onLost;

  /// The model and the language.
  final SpeechRoute route;

  final List<SpokenWord> _committed;
  final int _before;
  List<SpokenWord> _open = const [];

  SpeechTurn? _turn;
  TinyasrLiveRun? _run;
  bool _isStarting = false;
  bool _isFinishing = false;
  bool _isStopped = false;

  /// Where the run that hears, or the next one, begins.
  int _from;

  /// Up to where the run was given the sound, and has heard it.
  int _given = 0;
  int _heard = 0;

  /// Up to where the run had heard when it last had words; null before.
  int? _spokeAt;

  /// Up to where the words of this run are committed.
  int? _settledAt;
  bool _hasNews = false;

  /// What is written so far.
  SpokenText get text => SpokenText([..._committed, ..._open]);

  /// The words of it that stay as they are.
  List<SpokenWord> get committed => [..._committed];

  /// Whether it has written a word of its own.
  bool get hasWords => _committed.length > _before || _open.isNotEmpty;

  /// Whether everything that was given is written and committed, up to a pause
  /// or the end.
  bool get isCaughtUp => _run == null && !_isStarting && !_hasWork;

  /// Whether it writes, or has nothing to write; false while the engine gets
  /// ready.
  bool get isHearing => _run != null || isCaughtUp;

  /// Nothing before this place is needed to go on, whatever happens.
  int get needsFrom => _settledAt ?? _from;

  bool get _hasWork => _sound.beginning(_from) < _sound.end;

  /// Goes on with what there is. To be called when the sound has grown, paused
  /// or ended.
  void goOn() {
    if (_isStopped || _isStarting) return;
    if (_run != null) return _give();
    if (_hasWork) {
      unawaited(_start());
    } else {
      // Others may have the engine while nobody speaks.
      unawaited(_turn?.end());
      _turn = null;
    }
  }

  /// Gives up at once. Nothing is told after it; [text] stays.
  void stop() {
    _isStopped = true;
    unawaited(_turn?.end());
    _turn = null;
  }

  Future<void> _start() async {
    _isStarting = true;
    SpeechTurn? turn;
    try {
      turn = _turn ??= _take();
      final run = await turn.hearLive(_files, language: route.language);
      if (_isStopped) return;
      _isStarting = false;
      _run = run;
      _from = _given = _heard = _sound.beginning(_from);
      _spokeAt = _settledAt = null;
      _open = const [];
      _isFinishing = false;
      run.events.listen((event) {
        if (identical(_run, run) && !_isStopped) _onEvent(event);
      });
      run.add(Float32List(_samplesOf(_policy.silenceBefore)));
      _onChange();
      goOn();
    } on Object catch (reason) {
      // What ended the turn is told by the turn.
      if (reason is! SpeechTurnLost) _lose(reason);
    }
  }

  SpeechTurn _take() {
    final turn = _engine.turn(SpeechPriority.live);
    unawaited(
      turn.over.then((loss) {
        if (identical(_turn, turn)) _lose(SpeechTurnLost(loss));
      }),
    );
    return turn;
  }

  /// The engine is gone. What it had committed stays, and what it had not is
  /// heard again by the next one.
  void _lose(Object reason) {
    if (_isStopped) return;
    _from = needsFrom;
    _settledAt = null;
    _run = null;
    _isStarting = false;
    unawaited(_turn?.end());
    _turn = null;
    _onLost(reason);
  }

  /// Gives the run what it may have now, and ends it where the sound breaks.
  void _give() {
    final run = _run;
    if (run == null || _isFinishing) return;
    final end = _sound.breakAfter(_from)?.at;
    while (_given - _heard < _samplesOf(_policy.mostAhead)) {
      final piece = _sound.read(_given, end ?? _sound.end, most: _piece);
      if (piece.isNotEmpty) {
        run.add(piece);
        _given += piece.length;
        continue;
      }
      if (_given == end || end == null && _sound.isOver) {
        _isFinishing = true;
        run.finish();
      }
      return;
    }
  }

  void _onEvent(TinyasrEvent event) {
    switch (event) {
      case TinyasrCommitted(:final words):
        for (final word in words) {
          _committed.add(_wordOf(word, after: _committed.lastOrNull));
        }
        if (words.isNotEmpty) {
          _settledAt = math.max(_from, _samplesOf(_committed.last.end));
          _hasNews = true;
        }
      case TinyasrProvisional(:final open, :final tail):
        final words = <SpokenWord>[];
        for (final word in [...open, ...tail]) {
          words.add(
            _wordOf(
              word,
              after: words.lastOrNull ?? _committed.lastOrNull,
              isProvisional: true,
            ),
          );
        }
        if (words.isEmpty && _open.isEmpty) return;
        _open = words;
        _hasNews = true;
      case TinyasrProgress(:final position):
        _heard = math.max(
          _from,
          _from + _samplesOf(position) - _samplesOf(_policy.silenceBefore),
        );
        // Here, where the events of a step are complete: between them a word
        // would be committed and provisional at once.
        if (_hasNews) {
          _hasNews = false;
          _spokeAt = _heard;
          _onChange();
        } else if (_sound.isOver) {
          // Whoever waits for the last words sees that it gets on.
          _onChange();
        }
        if (!_isStopped && !_mayRenew()) _give();
      case TinyasrDone():
        _from = _sound.breakAfter(_from)?.next ?? _sound.end;
        _open = const [];
        _settledAt = null;
        _run = null;
        goOn();
        _onChange();
      case TinyasrFailed(:final reason):
        _lose(reason);
      // Paragraphs would change words that are committed.
      case TinyasrReplaced():
      case TinyasrPhraseEnd():
        break;
    }
  }

  /// Gives the run up for a new one when nobody spoke for long. It has no open
  /// words, so nothing is lost; and the new one hears the last moments again,
  /// in which a word may have begun.
  bool _mayRenew() {
    final after = _policy.renewsAfter;
    final run = _run;
    if (run == null || after == null || _isFinishing || _open.isNotEmpty) {
      return false;
    }
    final spokeAt = _spokeAt;
    if (_heard - (spokeAt ?? _from) < _samplesOf(after)) return false;
    final overlap = _samplesOf(_policy.renewalOverlap);
    final next = _heard - overlap;
    // Another language need not hear it either.
    final quietFrom = spokeAt == null ? _from : spokeAt + overlap;
    if (quietFrom < next && _isQuiet(quietFrom, next)) {
      _sound.forget(quietFrom, next);
    }
    _from = next;
    _settledAt = null;
    _run = null;
    unawaited(run.cancel());
    goOn();
    return true;
  }

  bool _isQuiet(int from, int to) =>
      !_meter.spans.any((span) => span.start < to && span.end > from);

  SpokenWord _wordOf(
    TinyasrWord word, {
    required SpokenWord? after,
    bool isProvisional = false,
  }) {
    final shift = _durationOf(_from) - _policy.silenceBefore;
    final earliest = after?.start ?? Duration.zero;
    final begins = _later(
      _later(word.start + shift, _durationOf(_from)),
      earliest,
    );
    final isApart =
        after != null && !word.isJoined && after.text.trimRight() == after.text;
    return SpokenWord(
      isApart ? ' ${word.text}' : word.text,
      start: begins,
      end: _later(word.end + shift, begins),
      isProvisional: isProvisional,
    );
  }

  /// 320 ms, the most the models hear at a time.
  static const int _piece = 5120;

  static Duration _later(Duration one, Duration other) =>
      one > other ? one : other;

  static int _samplesOf(Duration time) =>
      (time.inMicroseconds * SpeechSound.sampleRate / 1000000).round();

  static Duration _durationOf(int samples) =>
      Duration(microseconds: samples * 1000000 ~/ SpeechSound.sampleRate);
}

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
/// the sound, with its last words committed, and the next begins after it. One
/// that commits no word for long is given up for a new one. The engine is held
/// only while there is something to hear.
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
    required void Function(Object reason, StackTrace stackTrace) onLost,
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
  final void Function(Object reason, StackTrace stackTrace) _onLost;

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

  /// The last word of a run that was given up with words open.
  SpokenWord? _written;

  /// The words that such a run showed after that one, until the next run has
  /// written its own there.
  List<SpokenWord> _carried = const [];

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
      _open = _carried;
      _isFinishing = false;
      run.events.listen((event) {
        if (identical(_run, run) && !_isStopped) _onEvent(event);
      });
      run.add(Float32List(_samplesOf(_policy.silenceBefore)));
      _onChange();
      goOn();
    } on SpeechTurnLost {
      // The turn tells of it.
    } on Object catch (reason, stackTrace) {
      _lose(reason, stackTrace);
    }
  }

  SpeechTurn _take() {
    final turn = _engine.turn(SpeechPriority.live);
    unawaited(
      turn.over.then((loss) {
        if (identical(_turn, turn))
          _lose(SpeechTurnLost(loss), StackTrace.current);
      }),
    );
    return turn;
  }

  /// The engine is gone. What it had committed stays, and what it had not is
  /// heard again by the next one.
  void _lose(Object reason, StackTrace stackTrace) {
    if (_isStopped) return;
    _from = needsFrom;
    _settledAt = null;
    _run = null;
    _isStarting = false;
    unawaited(_turn?.end());
    _turn = null;
    _onLost(reason, stackTrace);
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
        for (final word in words.where(_isNew)) {
          _committed.add(_wordOf(word, after: _committed.lastOrNull));
        }
        if (words.isNotEmpty && _committed.isNotEmpty) {
          _overtake(_committed.last.end);
          _settledAt = math.max(_from, _samplesOf(_committed.last.end));
          _hasNews = true;
        }
      case TinyasrProvisional(:final open, :final tail):
        final words = <SpokenWord>[];
        for (final word in [...open, ...tail].where(_isNew)) {
          words.add(
            _wordOf(
              word,
              after: words.lastOrNull ?? _committed.lastOrNull,
              isProvisional: true,
            ),
          );
        }
        if (words.lastOrNull?.end case final until?) _overtake(until);
        words.addAll(_carried);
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
        // Words of the run before that this one said nothing of.
        _committed.addAll([
          for (final word in _carried)
            SpokenWord(word.text, start: word.start, end: word.end),
        ]);
        _open = _carried = const [];
        _settledAt = null;
        _run = null;
        goOn();
        _onChange();
      case TinyasrFailed(:final reason):
        _lose(reason, StackTrace.current);
      // Paragraphs would change words that are committed.
      case TinyasrReplaced():
      case TinyasrPhraseEnd():
        break;
    }
  }

  /// Gives the run up for a new one when nothing was committed for long: the
  /// library keeps all the sound since then, and hears it again and again.
  ///
  /// The words that are open stay: some are committed, and the others are shown
  /// until the new run, which hears that part again, has written its own.
  bool _mayRenew() {
    final after = _policy.renewsAfter;
    final run = _run;
    if (run == null || after == null || _isFinishing) return false;
    final written = _written;
    final since = written == null
        ? needsFrom
        : math.max(needsFrom, _samplesOf(written.end));
    if (_heard - since < _samplesOf(after)) return false;
    final overlap = _samplesOf(_policy.renewalOverlap);
    final int next;
    if (_open.isNotEmpty) {
      // A sentence that stopped long ago is whole.
      final isOver = _samplesOf(_open.last.end) < _heard - _context;
      final count = isOver ? _open.length : _cutOf(_open);
      _committed.addAll([
        for (final word in _open.take(count))
          SpokenWord(word.text, start: word.start, end: word.end),
      ]);
      final last = _written = _committed.last;
      _carried = _open = _open.sublist(count);
      // What was said before a word helps with the word.
      next = math.max(
        _from,
        isOver ? _heard - overlap : _samplesOf(last.end) - _context,
      );
    } else {
      next = math.max(_from, _heard - overlap);
      // Another language need not hear a silence either.
      final spokeAt = _spokeAt;
      final quietFrom = spokeAt == null ? _from : spokeAt + overlap;
      if (quietFrom < next && _isQuiet(quietFrom, next)) {
        _sound.forget(quietFrom, next);
      }
    }
    _from = next;
    _settledAt = null;
    _run = null;
    unawaited(run.cancel());
    goOn();
    _onChange();
    return true;
  }

  /// The run has words of its own up to [until].
  void _overtake(Duration until) => _carried = [
    for (final word in _carried)
      if (word.start >= until) word,
  ];

  /// How many of the [words] are committed when a run is given up: up to the
  /// longest pause between two of them, in the later half so that it gets on.
  static int _cutOf(List<SpokenWord> words) {
    final middle = (words.first.start + words.last.end) ~/ 2;
    var cut = math.max(1, words.length - 1);
    var longest = Duration.zero;
    for (var i = 1; i < words.length; i++) {
      final pause = words[i].start - words[i - 1].end;
      if (words[i - 1].end >= middle && pause > longest) {
        longest = pause;
        cut = i;
      }
    }
    return cut;
  }

  bool _isQuiet(int from, int to) =>
      !_meter.spans.any((span) => span.start < to && span.end > from);

  /// Whether [word] was not written by the run before, which heard the last
  /// moments too: it was said after that, and is not the end of its last word
  /// heard once more.
  bool _isNew(TinyasrWord word) {
    final written = _written;
    if (written == null) return true;
    int placeOf(Duration time) =>
        _from + math.max(0, _samplesOf(time - _policy.silenceBefore));
    final until = _samplesOf(written.end);
    if (placeOf((word.start + word.end) ~/ 2) < until) return false;
    return placeOf(word.start) >= until + _piece ||
        _bare(word.text) != _bare(written.text);
  }

  static String _bare(String word) => word.toLowerCase().replaceAll(
    RegExp(r'[^\p{L}\p{N}]', unicode: true),
    '',
  );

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

  /// 4 s, as the library does it where it cuts a sentence.
  static const int _context = 4 * SpeechSound.sampleRate;

  /// 320 ms, the most the models hear at a time.
  static const int _piece = 5120;

  static Duration _later(Duration one, Duration other) =>
      one > other ? one : other;

  static int _samplesOf(Duration time) =>
      (time.inMicroseconds * SpeechSound.sampleRate / 1000000).round();

  static Duration _durationOf(int samples) =>
      Duration(microseconds: samples * 1000000 ~/ SpeechSound.sampleRate);
}

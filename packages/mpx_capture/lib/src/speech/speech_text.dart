import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// What a host's recogniser makes of the sound of one recording or dictation,
/// after what was said before it.
///
/// The recogniser gets the sound from the start, and is asked for the text with
/// [goLive]. No sound waits here: how much it is given is limited by the
/// [RecordSpeechPolicy]. It tells of every change of [state].
final class SpeechText extends ChangeNotifier {
  /// Opens the recogniser of [speech] for a sound of [ownerKey].
  ///
  /// The text goes on after [before], which is as long as [at]. When what is
  /// [following]ed still waits for its last words, they come in too, cut to
  /// [kept]; its language is the likeliest here, and stays when it was picked.
  SpeechText(
    RecordSpeech speech,
    Object ownerKey, {
    required RecordSpeechPolicy policy,
    SpokenText before = const SpokenText(),
    Duration at = Duration.zero,
    SpeechText? following,
    RecordTrim? kept,
  }) : _policy = policy,
       _before = before,
       _at = at {
    final last = following?._own;
    final language = last?.language;
    try {
      _listening = speech.recogniser.listen(
        ownerKey,
        languages: [
          ?language,
          for (final other in speech.languagesFor(ownerKey))
            if (other != language) other,
        ],
      );
      if (last?.isLanguagePicked ?? false) _listening!.pickLanguage(language);
      _own = _listening!.speech.value;
      _listening!.speech.addListener(_onSpeech);
    } on Object catch (error) {
      _fail(SpeechFailure.failed(error));
    }
    if (following == null || following.isOver) return;
    _following = following;
    following.addListener(() {
      _before = following.state.text.within(kept);
      _tell();
      _mayEnd();
    });
  }

  /// In how many steps a standstill is counted. Time in which the app was
  /// suspended is one step at most.
  static const int _steps = 10;

  final RecordSpeechPolicy _policy;
  final Duration _at;
  final Completer<void> _over = Completer<void>();
  RecordListening? _listening;
  SpeechText? _following;
  SpokenText _before;
  LiveSpeech _own = const LiveSpeech();
  Timer? _standstill;
  int _samples = 0;
  bool _isSoundOver = false;
  bool _isDropped = false;

  /// Whether the recogniser was asked.
  bool isLive = false;

  /// Whether no word comes any more.
  bool get isOver =>
      _isDropped || _own.stage.isOver && (_following?.isOver ?? true);

  /// Completes once it [isOver].
  Future<void> get finished => _over.future;

  /// What was said so far, all of it, and what the recogniser does: for the
  /// sound before while only that is still written down.
  LiveSpeech get state {
    final following = _following;
    return _own.copyWith(
      text: _before.followedBy(_own.text, at: _at),
      stage: _own.stage.isOver && following != null && !following.isOver
          ? following.state.stage
          : null,
    );
  }

  /// Why it broke down; null when it did not.
  SpeechFailure? get failure => switch (_own.stage) {
    LiveSpeechStage$Failed(:final reason) => reason,
    _ => null,
  };

  void _tell() {
    if (!_isDropped) notifyListeners();
  }

  void _onSpeech() {
    _own = _listening!.speech.value;
    _watch();
    _tell();
    _mayEnd();
  }

  void _mayEnd() {
    if (!isOver || _over.isCompleted) return;
    _standstill?.cancel();
    _over.complete();
  }

  /// Gives the next [block] of sound, as far as it is to be written down.
  void hear(Float32List block) {
    if (_isSoundOver || _own.stage.isOver) return;
    _samples += block.length;
    final most = isLive ? _policy.longestWritten : _policy.keptBeforeLock;
    if (most != null && SampleTime.durationOf(_samples) > most) {
      // A gap would put every later word in the wrong place.
      return _endSound();
    }
    _listening?.hear(block);
  }

  /// Asks the recogniser. Once.
  void goLive() {
    if (isLive || _own.stage.isOver) return;
    isLive = true;
    _listening?.begin();
    if (_isSoundOver) _listening?.end();
    _watch();
  }

  /// The speaker paused.
  void pause() {
    if (!_isSoundOver) _listening?.pause();
  }

  /// Writes down in [language] alone; null for whichever is spoken.
  void pickLanguage(SpokenLanguage? language) {
    if (isLive && !_own.stage.isOver) _listening?.pickLanguage(language);
  }

  /// The sound is over; the last words may still come.
  void endSound() => isLive ? _endSound() : drop();

  void _endSound() {
    if (_isSoundOver) return;
    _isSoundOver = true;
    if (isLive) _listening?.end();
    _watch();
  }

  /// Counts while it should write and says nothing, anew from every change.
  void _watch() {
    _standstill?.cancel();
    if (!_isSoundOver || _own.stage is! LiveSpeechStage$Listening) return;
    var steps = 0;
    _standstill = Timer.periodic(_policy.stalledAfter ~/ _steps, (timer) {
      if (++steps < _steps) return;
      _fail(const SpeechFailure.failed('It stands still.'));
    });
  }

  void _fail(SpeechFailure reason) => _close(LiveSpeechStage.failed(reason));

  /// Waits for no more words: the text is what is there.
  void skip() {
    _following?.skip();
    _close(const LiveSpeechStage.done());
  }

  void _close(LiveSpeechStage stage) {
    if (_own.stage.isOver || _isDropped) return;
    _letGo();
    _own = _own.copyWith(text: _own.text.committed, stage: stage);
    _tell();
    _mayEnd();
  }

  void _letGo() {
    _standstill?.cancel();
    _listening?.speech.removeListener(_onSpeech);
    _listening?.letGo();
  }

  /// Lets the recogniser go, and tells nothing more. Not what it follows.
  void drop() {
    if (_isDropped) return;
    _letGo();
    _isDropped = true;
    _mayEnd();
  }
}

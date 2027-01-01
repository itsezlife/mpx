import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/recording/record_recogniser.dart';
import 'package:mpx_core/src/speech/live_speech.dart';
import 'package:mpx_core/src/speech/speech_failure.dart';
import 'package:mpx_core/src/speech/spoken_language.dart';
import 'package:mpx_core/src/speech/spoken_text.dart';

/// A [RecordRecogniser] that hears what a test tells it with
/// [FakeRecordListening.say].
final class FakeRecordRecogniser implements RecordRecogniser {
  /// Creates a recogniser.
  FakeRecordRecogniser({
    this.endsWithSound = true,
    this.beginsWith = const LiveSpeechStage.listening(),
  });

  /// Whether a listening is done as soon as its sound is over and it listens,
  /// or only when a test calls [FakeRecordListening.finish].
  bool endsWithSound;

  /// The stage a listening has once it is begun: downloading or loading for a
  /// model that comes late, or one that has to be asked for, until a test moves
  /// it with [FakeRecordListening.go].
  LiveSpeechStage beginsWith;

  /// Every listening, oldest first.
  final List<FakeRecordListening> listenings = [];

  /// The latest listening.
  FakeRecordListening get last => listenings.last;

  @override
  FakeRecordListening listen(
    Object ownerKey, {
    List<SpokenLanguage> languages = const [],
  }) {
    final listening = FakeRecordListening._(this, ownerKey, languages);
    listenings.add(listening);
    return listening;
  }
}

/// One listening of a [FakeRecordRecogniser].
final class FakeRecordListening implements RecordListening {
  FakeRecordListening._(this._owner, this.ownerKey, this.languages)
    : _speech = ValueNotifier(LiveSpeech(languages: languages));

  final FakeRecordRecogniser _owner;
  final ValueNotifier<LiveSpeech> _speech;

  /// Whose speech it is.
  final Object ownerKey;

  /// The languages it was told of.
  final List<SpokenLanguage> languages;

  /// Every block it heard.
  final List<Float32List> blocks = [];

  /// How often the speaker paused.
  int pauses = 0;

  /// Whether its text was asked for.
  bool hasBegun = false;

  /// Whether the sound ended.
  bool isSoundOver = false;

  /// Whether it was let go before it was done.
  bool isLetGo = false;

  /// How many samples it heard.
  int get samples => blocks.fold(0, (sum, block) => sum + block.length);

  /// Whether nothing changes any more.
  bool get isOver => isLetGo || _speech.value.stage.isOver;

  @override
  ValueListenable<LiveSpeech> get speech => _speech;

  // ---- What a test does ----

  /// Gives [text], the whole of it so far.
  void say(SpokenText text) => _set((speech) => speech.copyWith(text: text));

  /// Moves to [stage].
  void go(LiveSpeechStage stage) {
    _set((speech) => speech.copyWith(stage: stage));
    _mayFinish();
  }

  /// Is sure of [language].
  void detect(SpokenLanguage language) => _set(
    (speech) => speech.isLanguagePicked
        ? speech
        : speech.copyWith(language: () => language),
  );

  /// Is done, with [text] as the last words.
  void finish([SpokenText? text]) => _set(
    (speech) => speech.copyWith(
      text: (text ?? speech.text).committed,
      stage: const LiveSpeechStage.done(),
    ),
  );

  /// Breaks down.
  void fail([SpeechFailure reason = const SpeechFailure.failed()]) => _set(
    (speech) => speech.copyWith(
      text: speech.text.committed,
      stage: LiveSpeechStage.failed(reason),
    ),
  );

  // ---- What the session does ----

  @override
  void hear(Float32List block) {
    if (!isOver && !isSoundOver) blocks.add(block);
  }

  @override
  void begin() {
    if (isOver || hasBegun) return;
    hasBegun = true;
    go(_owner.beginsWith);
  }

  @override
  void pause() {
    if (isOver || isSoundOver) return;
    pauses++;
    _set((speech) => speech.copyWith(text: speech.text.committed));
  }

  @override
  void pickLanguage(SpokenLanguage? language) => _set(
    (speech) => speech.copyWith(
      text: const SpokenText(),
      language: () => language,
      isLanguagePicked: language != null,
      // It was asked for, and is on its way.
      stage: language != null && speech.stage is LiveSpeechStage$NeedsModel
          ? const LiveSpeechStage.loading()
          : null,
    ),
  );

  @override
  void end() {
    if (isOver) return;
    isSoundOver = true;
    _mayFinish();
  }

  @override
  void letGo() {
    if (!isOver) isLetGo = true;
  }

  void _mayFinish() {
    if (_speech.value.stage case LiveSpeechStage$NeedsModel(
      :final language,
    ) when isSoundOver) {
      return fail(SpeechFailure.noModel(language: language));
    }
    if (isSoundOver &&
        _owner.endsWithSound &&
        _speech.value.stage is LiveSpeechStage$Listening) {
      finish();
    }
  }

  void _set(LiveSpeech Function(LiveSpeech speech) change) {
    if (!isOver) _speech.value = change(_speech.value);
  }
}

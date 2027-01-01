import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/src/language/language_shares.dart';
import 'package:mpx_speech/src/language/speech_language_rules.dart';

/// Follows live speech and says when to ask an identifier for its language,
/// and what to make of the answer. It measures and fetches nothing: how much
/// was heard is told to it.
final class LanguageWatch {
  /// Begins with nothing heard.
  LanguageWatch({this.rules = const SpeechLanguageRules()});

  /// When, and how sure.
  final SpeechLanguageRules rules;

  Duration _sound = Duration.zero;
  Duration _speech = Duration.zero;
  Duration _grewAt = Duration.zero;
  Duration _asked = Duration.zero;
  LanguageShares? _answer;

  /// The language it was sure of last; null before.
  SpokenLanguage? get confirmed => _confirmed;
  SpokenLanguage? _confirmed;

  /// Whether the identifier is to be asked now that [sound] has come, with
  /// [speech] in it. To be called every [SpeechLanguageRules.looksEvery] while
  /// the identifier is free. Who gets true asks it.
  ///
  /// It is, when the speech reached another bar, and in a pause. While nothing
  /// is being written ([isWriting]) a longer pause after a word or two is
  /// enough. Once a language is [confirmed] it is asked in pauses and after
  /// each [SpeechLanguageRules.recentSpeech], for as long as somebody speaks.
  bool isDue({
    required Duration sound,
    required Duration speech,
    required bool isWriting,
  }) {
    if (sound - _sound < rules.leastNewSound) return false;
    final grown = speech - _speech;
    _sound = sound;
    _speech = speech;
    if (grown > Duration.zero) _grewAt = sound;
    if (speech <= _asked) return false;
    if (_confirmed != null) {
      // Another may follow at any time.
      final since = speech - _asked;
      final isPause = grown < rules.pauseBelow && since >= rules.leastSpeech;
      if (since < rules.recentSpeech && !isPause) return false;
      _asked = speech;
      return true;
    }
    if (_asked >= rules.mostSpeech) return false;

    final reachedBar = rules.bars.any(
      (step) => _asked < step.from && speech >= step.from,
    );
    final isPause = rules.barAfter(speech) == null
        ? !isWriting &&
              speech >= rules.leastSpeech &&
              sound - _grewAt >= rules.shortPauseAfter
        : grown < rules.pauseBelow && speech - _asked >= rules.pauseBelow;
    if (!reachedBar && !isPause) return false;
    _asked = speech;
    return true;
  }

  /// The language of [shares], which the identifier found in [speech], if it
  /// is sure enough of it; null when everything stays as it is.
  SpokenLanguage? judge(LanguageShares shares, {required Duration speech}) {
    _answer = shares;
    // Speech too short for a bar was asked about in a pause.
    final bar = rules.barAfter(speech) ?? rules.barAtEnd(speech);
    return _sure(shares, bar);
  }

  /// Whether to ask once more when the speaker has ended: it was never sure,
  /// and there is speech it was not asked about.
  bool isDueAtEnd({required Duration speech}) =>
      _confirmed == null && speech >= rules.leastSpeech && speech > _asked;

  /// The language at the end, where less has to do; null when it is not to be
  /// told. Without [shares] the last answer counts.
  SpokenLanguage? atEnd({required Duration speech, LanguageShares? shares}) =>
      switch (shares ?? _answer) {
        _ when _confirmed != null => _confirmed,
        final shares? => _sure(shares, rules.barAtEnd(speech)),
        null => null,
      };

  SpokenLanguage? _sure(LanguageShares shares, double? bar) {
    final top = shares.top;
    if (top == null || bar == null) return null;
    final confirmed = _confirmed;
    final isOther = confirmed != null && !confirmed.isSameBase(top.language);
    if (top.share <
        (isOther && bar < rules.switchBar ? rules.switchBar : bar)) {
      return null;
    }
    return _confirmed = top.language;
  }
}

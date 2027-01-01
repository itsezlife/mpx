import 'package:flutter/foundation.dart';

/// When an identifier is asked which language is spoken, and how sure it has
/// to be. All of it can be replaced.
@immutable
final class SpeechLanguageRules {
  /// Creates rules. The values that are not given are the default's.
  const SpeechLanguageRules({
    this.bars = const [
      (from: Duration(seconds: 1), bar: 0.85),
      (from: Duration(seconds: 2), bar: 0.75),
      (from: Duration(seconds: 5), bar: 0.60),
      (from: Duration(seconds: 10), bar: 0.50),
    ],
    this.switchBar = 0.80,
    this.endBar = 0.60,
    this.leastSpeech = const Duration(milliseconds: 500),
    this.likelyFrom = 0.10,
    this.looksEvery = const Duration(milliseconds: 700),
    this.leastNewSound = const Duration(milliseconds: 500),
    this.pauseBelow = const Duration(milliseconds: 100),
    this.shortPauseAfter = const Duration(seconds: 2),
    this.mostSpeech = const Duration(seconds: 30),
    this.recentSpeech = const Duration(seconds: 5),
    this.clipSound = const Duration(seconds: 90),
    this.fetchesForUnsure = false,
    this.keepsWithEnglish = true,
  });

  /// How sure it has to be from so much speech on, in order. Below the first
  /// it never is. Live speech is also looked at when it reaches one of them.
  final List<({Duration from, double bar})> bars;

  /// How sure, at least, to leave a language it was sure of before.
  final double switchBar;

  /// How sure when no more speech comes: at the end of live speech, in a pause
  /// after a word or two, and for a clip.
  final double endBar;

  /// The least speech to tell a language from when no more comes.
  final Duration leastSpeech;

  /// The least share of a language that is likely without being sure.
  final double likelyFrom;

  /// How often live speech is looked at.
  final Duration looksEvery;

  /// The least sound that has come since it was last looked at.
  final Duration leastNewSound;

  /// Less new speech than this since the last look is a pause.
  final Duration pauseBelow;

  /// How long a pause is when nothing is being written yet.
  final Duration shortPauseAfter;

  /// The most speech an identifier is given. Once it had that much and was not
  /// sure, it is not asked again.
  final Duration mostSpeech;

  /// How much of the last speech live speech is told from once its language is
  /// known. With all of it, a person who goes on in another language would have
  /// to say several times as much in it first.
  final Duration recentSpeech;

  /// How much of a clip is searched for speech, from its beginning.
  final Duration clipSound;

  /// Whether a model is fetched for a language of a clip that is only likely.
  final bool fetchesForUnsure;

  /// Whether live speech that was heard to be in another language stays in it
  /// when English follows, where one model writes both.
  ///
  /// The models write English words within any of their languages, but in
  /// English they make nonsense of the others, and everything that was said
  /// would be heard again in it.
  final bool keepsWithEnglish;

  /// How sure it has to be after so much [speech]; null when it cannot be.
  double? barAfter(Duration speech) =>
      bars.where((step) => speech >= step.from).lastOrNull?.bar;

  /// The same when no more speech comes.
  double? barAtEnd(Duration speech) {
    if (speech < leastSpeech) return null;
    final bar = barAfter(speech);
    return bar == null || bar > endBar ? endBar : bar;
  }

  /// A copy with the given values replaced.
  SpeechLanguageRules copyWith({
    List<({Duration from, double bar})>? bars,
    double? switchBar,
    double? endBar,
    Duration? leastSpeech,
    double? likelyFrom,
    Duration? looksEvery,
    Duration? leastNewSound,
    Duration? pauseBelow,
    Duration? shortPauseAfter,
    Duration? mostSpeech,
    Duration? recentSpeech,
    Duration? clipSound,
    bool? fetchesForUnsure,
    bool? keepsWithEnglish,
  }) => SpeechLanguageRules(
    bars: bars ?? this.bars,
    switchBar: switchBar ?? this.switchBar,
    endBar: endBar ?? this.endBar,
    leastSpeech: leastSpeech ?? this.leastSpeech,
    likelyFrom: likelyFrom ?? this.likelyFrom,
    looksEvery: looksEvery ?? this.looksEvery,
    leastNewSound: leastNewSound ?? this.leastNewSound,
    pauseBelow: pauseBelow ?? this.pauseBelow,
    shortPauseAfter: shortPauseAfter ?? this.shortPauseAfter,
    mostSpeech: mostSpeech ?? this.mostSpeech,
    recentSpeech: recentSpeech ?? this.recentSpeech,
    clipSound: clipSound ?? this.clipSound,
    fetchesForUnsure: fetchesForUnsure ?? this.fetchesForUnsure,
    keepsWithEnglish: keepsWithEnglish ?? this.keepsWithEnglish,
  );
}

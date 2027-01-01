import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/src/language/speech_language_rules.dart';

/// How live speech is written down, as one value. A preset for each platform;
/// every rule can be replaced.
///
/// | | Android | iOS | desktop | web |
/// | --- | --- | --- | --- | --- |
/// | a model is fetched for a language that is only likely | yes | no | yes | yes |
@immutable
final class LiveSpeechPolicy {
  /// Creates a policy. The values that are not given are the same on every
  /// platform.
  const LiveSpeechPolicy({
    this.language = const SpeechLanguageRules(),
    this.fetchesForLikely = true,
    this.keepsPicked = true,
    this.kept = const Duration(minutes: 10),
    this.silenceBefore = const Duration(milliseconds: 250),
    this.mostAhead = const Duration(seconds: 1),
    this.renewsAfter = const Duration(seconds: 12),
    this.renewalOverlap = const Duration(seconds: 1),
  });

  /// The preset of [platform].
  factory LiveSpeechPolicy.of(SoundPlatform platform) => switch (platform) {
    SoundPlatform.android => android,
    SoundPlatform.ios => ios,
    SoundPlatform.desktop => desktop,
    SoundPlatform.web => web,
  };

  /// Android.
  static const LiveSpeechPolicy android = LiveSpeechPolicy();

  /// iPhone and iPad: what the keyboards say about a person may not leave the
  /// device, and a download tells it to the server it comes from.
  static const LiveSpeechPolicy ios = LiveSpeechPolicy(fetchesForLikely: false);

  /// macOS, Windows and Linux.
  static const LiveSpeechPolicy desktop = LiveSpeechPolicy();

  /// A browser.
  static const LiveSpeechPolicy web = LiveSpeechPolicy();

  /// When the identifier is asked for the language, and how sure it has to be.
  final SpeechLanguageRules language;

  /// Whether a missing model is fetched for a language that somebody is only
  /// likely to speak, as its keyboard is there.
  ///
  /// Without it one is fetched for a language that was chosen, picked or heard.
  /// Until then a likely language starts only where its model is here, and
  /// otherwise the model waits to be asked for
  /// ([LiveSpeechStage.needsModel]).
  final bool fetchesForLikely;

  /// Whether a language that a person picks for a text is their choice from
  /// then on, as if they had chosen it alone in the settings; and to have the
  /// language told from the sound again, too. Otherwise a pick is for the text
  /// alone.
  final bool keepsPicked;

  /// How much sound that was written down is kept, so that another language can
  /// hear it again; null for all of it. Past it what was written stays, and
  /// another language begins after that.
  ///
  /// Sound that nobody heard yet is always kept. Ten minutes are 19 MB.
  final Duration? kept;

  /// The silence an engine hears before the first sample: without it a short
  /// first word can be lost.
  final Duration silenceBefore;

  /// How far the sound that was given to the engine may be ahead of what it
  /// heard. The rest waits in less memory.
  final Duration mostAhead;

  /// How long the engine may commit no word before it begins anew; null for
  /// never. The words that are shown by then stay: they are committed up to a
  /// pause between two of them, and the rest is heard again.
  ///
  /// It keeps the sound since the last word it committed, and hears all of it
  /// again three times a second. In many voices at once, or in a language it
  /// does not write, no sentence ends, and each second takes some 30 MB more.
  /// In a silence it grows too, slowly. Speech mostly commits within 8 s; a
  /// value below that cuts ordinary sentences.
  final Duration? renewsAfter;

  /// How much of the last sound is heard again then, so that a word that begins
  /// just there is whole.
  final Duration renewalOverlap;

  /// A copy with the given values replaced. [kept] and [renewsAfter] are
  /// functions, since null is a value of them.
  LiveSpeechPolicy copyWith({
    SpeechLanguageRules? language,
    bool? fetchesForLikely,
    bool? keepsPicked,
    ValueGetter<Duration?>? kept,
    Duration? silenceBefore,
    Duration? mostAhead,
    ValueGetter<Duration?>? renewsAfter,
    Duration? renewalOverlap,
  }) => LiveSpeechPolicy(
    language: language ?? this.language,
    fetchesForLikely: fetchesForLikely ?? this.fetchesForLikely,
    keepsPicked: keepsPicked ?? this.keepsPicked,
    kept: kept == null ? this.kept : kept(),
    silenceBefore: silenceBefore ?? this.silenceBefore,
    mostAhead: mostAhead ?? this.mostAhead,
    renewsAfter: renewsAfter == null ? this.renewsAfter : renewsAfter(),
    renewalOverlap: renewalOverlap ?? this.renewalOverlap,
  );
}

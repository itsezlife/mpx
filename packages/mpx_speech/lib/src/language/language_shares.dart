import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// What an identifier makes of some speech: a share of 1 for each language it
/// was asked about, and for none of them.
@immutable
final class LanguageShares {
  /// Creates the shares.
  const LanguageShares(this.languages, {this.other = 0, this.noSpeech = 0});

  /// The share of each language.
  final Map<SpokenLanguage, double> languages;

  /// The share of a language that is none of them.
  final double other;

  /// The share of nobody speaking.
  final double noSpeech;

  /// The language with the largest share and that share; null when [other] or
  /// [noSpeech] is larger, or there is none.
  ({SpokenLanguage language, double share})? get top {
    ({SpokenLanguage language, double share})? top;
    for (final MapEntry(key: language, value: share) in languages.entries) {
      if (share > (top?.share ?? 0)) top = (language: language, share: share);
    }
    if (top == null || other > top.share || noSpeech > top.share) return null;
    return top;
  }

  /// The languages with a share of [from] or more, the largest first.
  List<SpokenLanguage> likely(double from) => [
    for (final entry
        in languages.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value)))
      if (entry.value >= from) entry.key,
  ];

  @override
  bool operator ==(Object other) =>
      other is LanguageShares &&
      mapEquals(other.languages, languages) &&
      other.other == this.other &&
      other.noSpeech == noSpeech;

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered([
      for (final entry in languages.entries)
        Object.hash(entry.key, entry.value),
    ]),
    other,
    noSpeech,
  );

  @override
  String toString() =>
      'LanguageShares($languages, other: $other, noSpeech: $noSpeech)';
}

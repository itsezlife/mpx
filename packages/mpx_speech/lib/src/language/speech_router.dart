import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/src/language/language_shares.dart';
import 'package:mpx_speech/src/language/speech_language_rules.dart';
import 'package:mpx_speech/src/models/speech_model_catalogue.dart';

/// A model and the language it is to write.
@immutable
final class SpeechRoute {
  /// Creates a route.
  const SpeechRoute(this.model, this.language);

  /// The model.
  final SpeechModelEntry model;

  /// The language, by a tag of the model.
  final SpokenLanguage language;

  @override
  bool operator ==(Object other) =>
      other is SpeechRoute &&
      other.model == model &&
      other.language == language;

  @override
  int get hashCode => Object.hash(model, language);

  @override
  String toString() => 'SpeechRoute(${model.file.id}, $language)';
}

/// Decides which model writes which language, from what there is and what the
/// person is likely to speak. A value: one is made for each speech.
@immutable
final class SpeechRouter {
  /// Creates a router over [catalogue].
  const SpeechRouter({
    required this.catalogue,
    this.candidates = const [],
    this.chosen = const [],
    this.variants = const [],
    this.rules = const SpeechLanguageRules(),
  });

  /// The models.
  final SpeechModelCatalogue catalogue;

  /// The languages the person is likely to speak, likeliest first, as
  /// `SpeechCandidates` gives them.
  final List<SpokenLanguage> candidates;

  /// The languages the person wants to be heard in and no other; empty when
  /// the language is told from the sound.
  final List<SpokenLanguage> chosen;

  /// The variants the person picked.
  final List<SpokenLanguage> variants;

  /// How sure an identifier has to be.
  final SpeechLanguageRules rules;

  /// Whether an identifier has anything to decide in live speech.
  bool get isTold => audible.length > 1;

  /// The languages live speech may turn out to be in: those that were chosen,
  /// or the candidates and what the models on the device write besides.
  ///
  /// A model that is here for a candidate brings in none of its other
  /// languages but English: close ones are easily taken for each other, and the
  /// person has no keyboard for it.
  Set<SpokenLanguage> get audible {
    bool isServed(SpokenLanguage language) => catalogue.best(language) != null;
    if (chosen.isNotEmpty) {
      return {...chosen.where(isServed).map((language) => language.base)};
    }
    return {
      for (final candidate in candidates)
        if (isServed(candidate)) candidate.base,
      for (final entry in catalogue.entries)
        if (entry.isHere)
          for (final language in entry.file.languages)
            if (!_isSibling(language, entry)) language.base,
    };
  }

  /// What live speech starts in: the first candidate, or the first of the
  /// chosen that is one. Where no candidate has a model, a model that is here
  /// starts, or the first. Null when there is none.
  ///
  /// With [mayFetch] only what is here starts, or what may be fetched for its
  /// language; null too when that is none of them.
  SpeechRoute? start({bool Function(SpokenLanguage language)? mayFetch}) {
    bool starts(SpeechRoute route) =>
        mayFetch == null || route.model.isHere || mayFetch(route.language);
    final wanted = chosen.isEmpty
        ? candidates
        : [
            ...candidates.where((other) => chosen.any(other.isSameBase)),
            ...chosen,
          ];
    var isServed = false;
    for (final language in wanted) {
      final best = _best(language);
      if (best == null) continue;
      isServed = true;
      if (starts(best)) return best;
      if (_here(language) case final route?) return route;
    }
    // A model for somebody else is no answer to one that is only missing.
    if (isServed) return null;
    final model =
        catalogue.entries.where((entry) => entry.isHere).firstOrNull ??
        catalogue.entries.firstOrNull;
    if (model == null) return null;
    final route = _in(model, model.file.languages.first);
    return starts(route) ? route : null;
  }

  /// What live speech goes on in when [language] is heard: the model with the
  /// id [current] if it writes it, else one that is here, else the best to
  /// fetch. Null when it is not [audible].
  SpeechRoute? switchTo(SpokenLanguage language, {SpeechModelId? current}) {
    if (!audible.contains(language.base)) return null;
    final model = current == null ? null : catalogue.entryOf(current);
    if (model != null && model.serves(language)) return _in(model, language);
    return asked(language);
  }

  /// What writes [language] when a person asks for it: a model that is here,
  /// else the best to fetch. Null when there is none.
  SpeechRoute? asked(SpokenLanguage language) =>
      _here(language) ?? _best(language);

  /// What a clip is written in, from the [shares] an identifier found in
  /// [speech]; null when there is no identifier. Anybody may speak in a clip,
  /// so neither the chosen languages nor the candidates limit it.
  ClipRoute clip(LanguageShares? shares, {required Duration speech}) {
    final bar = rules.barAtEnd(speech);
    final isSilent =
        shares != null &&
        shares.noSpeech > shares.other &&
        shares.languages.values.every((share) => shares.noSpeech > share);
    if (shares == null || bar == null || isSilent) {
      final route = start();
      return route == null
          ? const ClipRoute.refused(SpeechFailure.languageUnknown())
          : ClipRoute.found(route, isSure: false);
    }
    if (shares.top case (:final language, :final share) when share >= bar) {
      final route = asked(language);
      return route == null
          ? ClipRoute.refused(SpeechFailure.languageNotSupported(language))
          : ClipRoute.found(route, isSure: true);
    }
    if (shares.other < bar) {
      final likely = shares.likely(rules.likelyFrom);
      final route =
          likely.map(_here).nonNulls.firstOrNull ??
          (rules.fetchesForUnsure
              ? likely.map(_best).nonNulls.firstOrNull
              : null);
      if (route != null) return ClipRoute.found(route, isSure: false);
    }
    return const ClipRoute.refused(SpeechFailure.languageNotSupported());
  }

  bool _isSibling(SpokenLanguage language, SpeechModelEntry entry) =>
      !language.isSameBase(_english) &&
      !candidates.any(language.isSameBase) &&
      candidates.any(
        (candidate) =>
            !candidate.isSameBase(_english) && entry.serves(candidate),
      );

  static const SpokenLanguage _english = SpokenLanguage('en');

  SpeechRoute? _best(SpokenLanguage language) {
    final model = catalogue.best(language, others: candidates);
    return model == null ? null : _in(model, language);
  }

  SpeechRoute? _here(SpokenLanguage language) {
    final model = SpeechModelCatalogue([
      ...catalogue.entries.where((entry) => entry.isHere),
    ]).best(language, others: candidates);
    return model == null ? null : _in(model, language);
  }

  SpeechRoute _in(SpeechModelEntry model, SpokenLanguage language) =>
      SpeechRoute(model, model.tagOf(language, picked: variants)!);
}

/// What becomes of a clip once its language was listened for.
@immutable
sealed class ClipRoute {
  const ClipRoute();

  /// It is written by [route].
  const factory ClipRoute.found(SpeechRoute route, {required bool isSure}) =
      ClipRoute$Found;

  /// It is not written.
  const factory ClipRoute.refused(SpeechFailure failure) = ClipRoute$Refused;
}

/// See [ClipRoute.found].
final class ClipRoute$Found extends ClipRoute {
  /// Creates the outcome.
  const ClipRoute$Found(this.route, {required this.isSure});

  /// The model and the language.
  final SpeechRoute route;

  /// Whether the language was heard for certain, not only likely.
  final bool isSure;

  @override
  bool operator ==(Object other) =>
      other is ClipRoute$Found &&
      other.route == route &&
      other.isSure == isSure;

  @override
  int get hashCode => Object.hash(route, isSure);

  @override
  String toString() => 'ClipRoute.found($route, isSure: $isSure)';
}

/// See [ClipRoute.refused].
final class ClipRoute$Refused extends ClipRoute {
  /// Creates the outcome.
  const ClipRoute$Refused(this.failure);

  /// Why.
  final SpeechFailure failure;

  @override
  bool operator ==(Object other) =>
      other is ClipRoute$Refused && other.failure == failure;

  @override
  int get hashCode => failure.hashCode;

  @override
  String toString() => 'ClipRoute.refused($failure)';
}

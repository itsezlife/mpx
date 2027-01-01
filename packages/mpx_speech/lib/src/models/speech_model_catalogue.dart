import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/src/models/speech_model_file.dart';

/// The models there are to choose from, and which of them serves a language:
/// a value without files or a network.
///
/// More than one model may serve a language. Each has a quality for it: a
/// model that can write it in more ways is better, and so is one that names
/// the way it writes.
@immutable
final class SpeechModelCatalogue {
  /// A catalogue of [entries] in the order given.
  const SpeechModelCatalogue(this.entries);

  /// Makes a catalogue of what a source [listed] and what is [installed].
  ///
  /// Left out of the listed are models for a newer engine than
  /// [engineVersion], all but the newest of those for the same languages, and
  /// those others make superfluous. An installed one that is not listed stays,
  /// after the others.
  factory SpeechModelCatalogue.of({
    required Iterable<SpeechModelFile> listed,
    required Iterable<SpeechModelFile> installed,
    int? engineVersion,
  }) {
    final here = {for (final file in installed) file.id};
    final newest = <String, SpeechModelFile>{};
    for (final file in listed) {
      if (file.kind != SpeechModelKind.recogniser) continue;
      if (engineVersion != null && file.version > engineVersion) continue;
      final line = ({
        for (final language in file.languages) language.base.tag,
      }.toList()..sort()).join(' ');
      final other = newest[line];
      if (other == null ||
          file.version > other.version ||
          file.version == other.version && _waysOf(file) > _waysOf(other)) {
        newest[line] = file;
      }
    }
    final offered = [
      for (final file in newest.values)
        SpeechModelEntry(file, isHere: here.contains(file.id)),
    ];
    // One at a time: two that replace each other must not both go.
    while (true) {
      final index = offered.lastIndexWhere(
        (entry) => entry._isSuperseded(offered),
      );
      if (index < 0) break;
      offered.removeAt(index);
    }
    final ids = {for (final entry in offered) entry.file.id};
    return SpeechModelCatalogue([
      ...offered,
      for (final file in installed)
        if (file.kind == SpeechModelKind.recogniser && !ids.contains(file.id))
          SpeechModelEntry(file, isHere: true),
    ]);
  }

  /// How many ways of writing its languages [file] has and names.
  static int _waysOf(SpeechModelFile file) => file.languages.fold(
    0,
    (ways, language) => ways + (language == language.base ? 2 : 3),
  );

  /// The models.
  final List<SpeechModelEntry> entries;

  /// The languages some model serves, without a variant, in order.
  List<SpokenLanguage> get languages => {
    for (final entry in entries)
      for (final language in entry.file.languages) language.base,
  }.toList();

  /// The model with [id]; null when there is none.
  SpeechModelEntry? entryOf(SpeechModelId id) =>
      entries.where((entry) => entry.file.id == id).firstOrNull;

  /// The model for [language] where [others] may be spoken too: a better one
  /// first, then one that serves more of the others, then one that is here,
  /// and of equals the first. Null when none serves it.
  SpeechModelEntry? best(
    SpokenLanguage language, {
    Iterable<SpokenLanguage> others = const [],
  }) {
    SpeechModelEntry? best;
    var highest = 0;
    for (final entry in entries) {
      final score = entry.score(language, others: others);
      if (score > highest) {
        best = entry;
        highest = score;
      }
    }
    return best;
  }

  @override
  bool operator ==(Object other) =>
      other is SpeechModelCatalogue && listEquals(other.entries, entries);

  @override
  int get hashCode => Object.hashAll(entries);
}

/// A recogniser of a [SpeechModelCatalogue].
@immutable
final class SpeechModelEntry {
  /// Creates an entry.
  const SpeechModelEntry(this.file, {required this.isHere});

  /// The file.
  final SpeechModelFile file;

  /// Whether it is on the device, in this revision or in an older one.
  final bool isHere;

  /// How well it serves [language]: 0 when it does not.
  int quality(SpokenLanguage language) {
    final variants = variantsOf(language);
    if (variants.isEmpty) return 0;
    final isNamed = variants.any((variant) => variant != variant.base);
    return variants.length * 2 + (isNamed ? 1 : 0);
  }

  /// What decides between the models of one [language]: 1000 for each step of
  /// quality, 10 for each of [others] it serves too, and 1 when it is here. 0 when it does not serve it.
  int score(
    SpokenLanguage language, {
    Iterable<SpokenLanguage> others = const [],
  }) {
    final quality = this.quality(language);
    if (quality == 0) return 0;
    final beside = {
      for (final other in others)
        if (!other.isSameBase(language) && serves(other)) other.base,
    };
    return quality * 1000 + beside.length * 10 + (isHere ? 1 : 0);
  }

  /// Whether it writes [language], in whatever variant.
  bool serves(SpokenLanguage language) =>
      file.languages.any((other) => other.isSameBase(language));

  /// The tags it knows [language] by.
  List<SpokenLanguage> variantsOf(SpokenLanguage language) => [
    for (final other in file.languages)
      if (other.isSameBase(language)) other,
  ];

  /// The tag to write [language] with, as the file has it: of the variants
  /// that were [picked] the one of this language, else the tag itself, else
  /// one of the same script, else the one without a variant, else the first.
  /// Null when it does not serve it.
  SpokenLanguage? tagOf(
    SpokenLanguage language, {
    Iterable<SpokenLanguage> picked = const [],
  }) {
    final variants = variantsOf(language);
    final script = language.tag
        .replaceAll('_', '-')
        .split('-')
        .elementAtOrNull(1);
    return variants.where(picked.contains).firstOrNull ??
        variants.where((variant) => variant == language).firstOrNull ??
        variants
            .where(
              (variant) =>
                  script != null &&
                  variant == SpokenLanguage('${language.base.tag}-$script'),
            )
            .firstOrNull ??
        variants.where((variant) => variant == variant.base).firstOrNull ??
        variants.firstOrNull;
  }

  /// Whether the others do all it does: each of its languages has another that
  /// serves it at least as well, and for one of them better; or one with more
  /// languages serves them all as well.
  bool _isSuperseded(List<SpeechModelEntry> all) {
    final others = [
      for (final entry in all)
        if (!identical(entry, this)) entry,
    ];
    final bases = {for (final language in file.languages) language.base};
    bool isAsGood(SpeechModelEntry other, SpokenLanguage language) =>
        other.quality(language) >= quality(language);
    final isCovered = bases.every(
      (language) => others.any((other) => isAsGood(other, language)),
    );
    if (!isCovered) return false;
    return bases.any(
          (language) => others.any(
            (other) => other.quality(language) > quality(language),
          ),
        ) ||
        others.any(
          (other) =>
              {
                    for (final language in other.file.languages) language.base,
                  }.length >
                  bases.length &&
              bases.every((language) => isAsGood(other, language)),
        );
  }

  @override
  bool operator ==(Object other) =>
      other is SpeechModelEntry && other.file == file && other.isHere == isHere;

  @override
  int get hashCode => Object.hash(file, isHere);

  @override
  String toString() => 'SpeechModelEntry(${file.id}, isHere: $isHere)';
}

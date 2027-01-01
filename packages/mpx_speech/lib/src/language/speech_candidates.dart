import 'package:mpx_core/mpx_core.dart';

/// The languages a person is likely to speak, from what a device and an app
/// say about them.
abstract final class SpeechCandidates {
  /// What a keyboard calls itself when it writes no language.
  static const Set<String> _notSpoken = {
    '',
    'und',
    'mul',
    'mis',
    'zxx',
    'emoji',
    'dictation',
  };

  /// What models call a language that goes by another tag elsewhere.
  static const Map<String, String> _otherNames = {
    'nb': 'no-Bokmål',
    'nn': 'no-Nynorsk',
    'iw': 'he',
    'in': 'id',
    'ckb': 'ku-Sorani',
    'kmr': 'ku-Kurmanji',
    'zh-hk': 'yue',
    'zh-mo': 'yue',
    'zh-hant-hk': 'yue',
    'zh-hant-mo': 'yue',
    'zh-yue': 'yue',
    'zh-tw': 'zh-Hant',
    'zh-cn': 'zh-Hans',
    'zh-sg': 'zh-Hans',
  };

  /// At most [atMost] languages, likeliest first, each once whatever its
  /// script or region: the [keyboards], the one in use first, and then those
  /// of the [app], its own before the system's.
  ///
  /// [lastHeard], the language the person was last heard in for certain, leads
  /// when no keyboard is on the screen to say otherwise.
  static List<SpokenLanguage> of({
    Iterable<SpokenLanguage> keyboards = const [],
    Iterable<SpokenLanguage> app = const [],
    SpokenLanguage? lastHeard,
    bool isKeyboardUp = false,
    int atMost = 4,
  }) {
    final candidates = <SpokenLanguage>[];
    for (final given in [if (!isKeyboardUp) ?lastHeard, ...keyboards, ...app]) {
      if (candidates.length == atMost) break;
      final language = named(given);
      if (language == null || candidates.any(language.isSameBase)) continue;
      candidates.add(language);
    }
    return candidates;
  }

  /// [language] by the name models have for it; null when it is none that is
  /// spoken.
  static SpokenLanguage? named(SpokenLanguage language) {
    final tag = language.tag.replaceAll('_', '-').toLowerCase();
    final parts = tag.split('-');
    if (_notSpoken.contains(parts.first)) return null;
    final other = _otherNames[tag] ?? _otherNames[parts.first];
    return other == null ? language : SpokenLanguage(other);
  }
}

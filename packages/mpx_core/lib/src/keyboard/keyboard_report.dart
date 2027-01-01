import 'dart:ui';

import 'package:meta/meta.dart';

/// What a platform says of the user's keyboards, as it says it: tags of
/// languages, and words that stand where a tag should.
@immutable
final class KeyboardReport {
  /// Creates the report.
  const KeyboardReport({this.current, this.all = const []});

  /// The tag of the keyboard in use; null where the platform does not say,
  /// which a phone does not while nothing is typed into.
  final String? current;

  /// The tags of all of them, in the order of the system's settings.
  final List<String> all;

  /// The codes that stand for no particular language. `zz` is what Android's
  /// keyboards call a bare Latin layout.
  static const Set<String> _noLanguage = {'mul', 'und', 'zxx', 'mis', 'zz'};

  static final RegExp _languageCode = RegExp(r'^[a-z]{2,3}$');
  static final RegExp _madeUpCode = RegExp(r'^q[a-t][a-z]$');
  static final RegExp _scriptCode = RegExp(r'^[a-zA-Z]{4}$');
  static final RegExp _regionCode = RegExp(r'^([a-zA-Z]{2}|[0-9]{3})$');
  static final RegExp _separators = RegExp('[-_#]+');

  /// The languages, each once, that of the keyboard in use first.
  ///
  /// [before] is the one that led until now. It goes on leading while the
  /// keyboard in use has no language (emoji, dictation) or is not told, unless
  /// its keyboard is gone.
  List<Locale> languages({Locale? before}) {
    final others = {for (final tag in all) ?_languageOf(tag)};
    final first = switch (current) {
      final tag? => _languageOf(tag),
      null => null,
    };
    return {
      ?first ?? (others.contains(before) ? before : null),
      ...others,
    }.toList(growable: false);
  }

  static Locale? _languageOf(String tag) {
    final [language, ...rest] = tag.split(_separators);
    final code = language.toLowerCase();
    if (!_languageCode.hasMatch(code) ||
        _noLanguage.contains(code) ||
        _madeUpCode.hasMatch(code)) {
      return null;
    }
    String? script, region;
    // A single letter begins an extension, whose parts only look like these.
    for (final part in rest.takeWhile((part) => part.length > 1)) {
      if (_scriptCode.hasMatch(part)) {
        script ??= part[0].toUpperCase() + part.substring(1).toLowerCase();
      } else if (_regionCode.hasMatch(part)) {
        region ??= part.toUpperCase();
      }
    }
    return Locale.fromSubtags(
      languageCode: code,
      scriptCode: script,
      countryCode: region == 'ZZ' ? null : region,
    );
  }
}

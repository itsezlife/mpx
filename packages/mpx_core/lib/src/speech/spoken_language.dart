import 'package:flutter/foundation.dart';

/// A language speech is in, by its tag: `en`, `pt-BR`, `uz-Cyrl`.
///
/// Two are equal when their tags differ only in case or in `_` for `-`, which
/// is how the same language comes from a keyboard, a model and a server.
@immutable
final class SpokenLanguage {
  /// Names the language with [tag].
  const SpokenLanguage(this.tag);

  /// The tag as it was given.
  final String tag;

  /// The language without its script, region or variant: `uz` of `uz-Cyrl`.
  SpokenLanguage get base => SpokenLanguage(_canonical.split('-').first);

  /// Whether [other] is the same language, whatever the script or the region.
  bool isSameBase(SpokenLanguage other) => base == other.base;

  String get _canonical => tag.replaceAll('_', '-').toLowerCase();

  @override
  bool operator ==(Object other) =>
      other is SpokenLanguage && other._canonical == _canonical;

  @override
  int get hashCode => _canonical.hashCode;

  @override
  String toString() => 'SpokenLanguage($tag)';
}

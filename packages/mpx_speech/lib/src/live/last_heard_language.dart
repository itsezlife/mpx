import 'package:mpx_core/mpx_core.dart';

/// Where the language a person was last heard in for certain is kept: the next
/// live speech starts in it. A host stores it with its settings.
///
/// [language] is read at the start of live speech and written in the middle of
/// it, so neither may wait for a disk.
abstract interface class LastHeardLanguage {
  /// Keeps it as long as the app runs.
  factory LastHeardLanguage.inMemory([SpokenLanguage? language]) = _InMemory;

  /// The language; null when nobody was heard yet.
  abstract SpokenLanguage? language;
}

final class _InMemory implements LastHeardLanguage {
  _InMemory([this.language]);

  @override
  SpokenLanguage? language;
}

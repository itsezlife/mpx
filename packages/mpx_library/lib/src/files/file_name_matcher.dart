import 'package:mpx_library/src/files/file_entry.dart';
import 'package:mpx_library/src/files/file_search.dart';
import 'package:mpx_library/src/intake/file_intake.dart';

/// Finds files by name among the ones at hand, with no source asked.
///
/// A file matches when its name contains the query, ignoring case, or when
/// the two contain one another written in Latin letters: "privet" finds
/// "Привет.txt" and "привет" finds "privet.txt". Folders never match. An
/// empty query matches every file.
final class FileNameMatcher {
  /// The matcher of [query].
  FileNameMatcher(FileSearchQuery query) : this._(query.text.toLowerCase());

  FileNameMatcher._(this._needle) : _latinNeedle = _latinOf(_needle);

  final String _needle;
  final String _latinNeedle;

  // Built once: a list is matched again at every letter typed.
  late final bool _isCyrillic = _hasCyrillic(_needle);

  /// Whether [entry] is a file whose name matches.
  bool matches(FileEntry entry) => switch (entry) {
    FileEntry$Folder() => false,
    FileEntry$File(:final file) => matchesFile(file),
  };

  /// Whether the name of [file] matches.
  bool matchesFile(IntakeFile file) {
    final name = file.name.toLowerCase();
    if (name.contains(_needle)) return true;
    // Latin against Latin was just compared, and folding it too would find
    // "mi" for "my". A needle of signs alone folds to nothing, which every
    // name contains.
    if (_latinNeedle.isEmpty || !(_isCyrillic || _hasCyrillic(name))) {
      return false;
    }
    return _latinOf(name).contains(_latinNeedle);
  }

  /// The files of [entries] that match, in their order.
  List<IntakeFile> filter(Iterable<FileEntry> entries) => [
    for (final entry in entries)
      if (entry case FileEntry$File(:final file) when matchesFile(file)) file,
  ];

  static bool _hasCyrillic(String lower) =>
      lower.runes.any((rune) => rune >= 0x0400 && rune <= 0x04ff);

  // Lower-case text in Latin letters, with "y" folded into "i": people write
  // й and ы, and the first half of ю and я, with either.
  static String _latinOf(String lower) {
    final latin = StringBuffer();
    for (final rune in lower.runes) {
      final letter = String.fromCharCode(rune);
      latin.write(_latin[letter] ?? letter);
    }
    return latin.toString();
  }

  static const Map<String, String> _latin = {
    'y': 'i',
    'а': 'a',
    'б': 'b',
    'в': 'v',
    'г': 'g',
    'ґ': 'g',
    'д': 'd',
    'е': 'e',
    'ё': 'e',
    'є': 'ie',
    'ж': 'zh',
    'з': 'z',
    'и': 'i',
    'і': 'i',
    'ї': 'i',
    'й': 'i',
    'к': 'k',
    'л': 'l',
    'м': 'm',
    'н': 'n',
    'о': 'o',
    'п': 'p',
    'р': 'r',
    'с': 's',
    'т': 't',
    'у': 'u',
    'ў': 'u',
    'ф': 'f',
    'х': 'h',
    'ц': 'ts',
    'ч': 'ch',
    'ш': 'sh',
    'щ': 'sch',
    'ъ': '',
    'ы': 'i',
    'ь': '',
    'э': 'e',
    'ю': 'iu',
    'я': 'ia',
  };
}

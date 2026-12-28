import 'package:mpx_library/src/files/file_cursor.dart';
import 'package:mpx_library/src/files/file_name_matcher.dart';
import 'package:mpx_library/src/files/file_search.dart';

/// A [FileSearchSource] over scripted sections, for tests and demos. Meets
/// `FileSearchContract`.
///
/// It answers the files of [sections] whose names match, [pageSize] files a
/// page, a section cut by a page going on in the next one.
final class FakeFileSearchSource implements FileSearchSource {
  /// Creates the source over [sections].
  FakeFileSearchSource({this.sections = const [], this.pageSize = 20})
    : assert(pageSize > 0, 'A page holds at least one file.');

  /// The files there are to find.
  List<FileSearchSection> sections;

  /// How many files a page holds at most.
  final int pageSize;

  /// The code every search fails with; null to answer.
  String? failure;

  /// What a search asked for from now on waits for before it answers. Give
  /// two searches futures of their own to have the first answer last.
  Future<void>? hold;

  /// Every search asked for, in order.
  final List<({FileSearchQuery query, FileCursor? cursor})> requests = [];

  @override
  Future<FileSearchOutcome> search(
    FileSearchQuery query, {
    FileCursor? cursor,
  }) async {
    requests.add((query: query, cursor: cursor));
    if (hold case final hold?) await hold;
    if (failure case final code?) return FileSearchOutcome.failed(code: code);
    final matcher = FileNameMatcher(query);
    final found = [
      for (final section in sections)
        for (final file in section.files)
          if (matcher.matchesFile(file)) (section.header, file),
    ];
    final offset = cursor == null ? 0 : int.parse(cursor.value);
    final page = found.skip(offset).take(pageSize).toList();
    if (page.isEmpty) return const FileSearchOutcome.nothing();
    final end = offset + page.length;
    return FileSearchOutcome.page([
      for (final header in {for (final (header, _) in page) header})
        FileSearchSection(header, [
          for (final (of, file) in page)
            if (of == header) file,
        ]),
    ], next: end < found.length ? FileCursor('$end') : null);
  }
}

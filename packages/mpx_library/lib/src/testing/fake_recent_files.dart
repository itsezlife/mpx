import 'package:mpx_library/src/files/file_cursor.dart';
import 'package:mpx_library/src/files/file_sort.dart';
import 'package:mpx_library/src/files/files_op.dart';
import 'package:mpx_library/src/files/recent_files.dart';
import 'package:mpx_library/src/intake/file_intake.dart';

/// A [RecentFiles] over a list, for tests and demos. Meets
/// `RecentFilesContract`.
///
/// With [appliesSort] it answers in the sort asked for; without, in the
/// order of [files] and with no order stated, as a server does.
final class FakeRecentFiles implements RecentFiles {
  /// Creates the source over [files].
  FakeRecentFiles({
    this.kind = RecentFilesKind.local,
    this.files = const [],
    this.appliesSort = true,
  });

  @override
  final RecentFilesKind kind;

  /// The files it has.
  List<IntakeFile> files;

  /// Whether it applies the sort itself.
  final bool appliesSort;

  /// The code every page fails with; null to answer.
  String? failure;

  /// What a page asked for from now on waits for before it answers.
  Future<void>? hold;

  /// Every page asked for, in order.
  final List<({FileCursor? cursor, int limit, FileSort sort})> requests = [];

  @override
  Future<RecentFilesOutcome> page({
    required int limit,
    FileCursor? cursor,
    FileSort sort = FileSort.date,
  }) async {
    if (limit <= 0) throw ArgumentError.value(limit, 'limit', 'not > 0');
    requests.add((cursor: cursor, limit: limit, sort: sort));
    if (hold case final hold?) await hold;
    return FilesOp.reportRecents(kind, _answer(limit, cursor, sort));
  }

  RecentFilesOutcome _answer(int limit, FileCursor? cursor, FileSort sort) {
    if (failure case final code?) return RecentFilesOutcome.failed(code: code);
    final all = appliesSort ? sort.sorted(files) : files;
    final offset = cursor == null ? 0 : int.parse(cursor.value);
    final page = all.skip(offset).take(limit).toList();
    if (page.isEmpty) return const RecentFilesOutcome.nothing();
    final end = offset + page.length;
    return RecentFilesOutcome.page(
      List.unmodifiable(page),
      order: appliesSort ? sort : null,
      next: end < all.length ? FileCursor('$end') : null,
    );
  }
}

import 'package:flutter/foundation.dart';
import 'package:mpx_library/src/files/file_sort.dart';
import 'package:mpx_library/src/files/files_op.dart';
import 'package:mpx_library/src/files/recent_files.dart';

/// Which source a [RecentFilesFallback] settled on, and its first page.
@immutable
final class RecentFilesChoice {
  /// Creates the choice.
  const RecentFilesChoice(this.source, this.outcome);

  /// The source [outcome] is from, asked for the pages after it; null when
  /// no source had a file and none failed.
  final RecentFiles? source;

  /// The source's first page; nothing when every source is empty; the first
  /// failure when no source has files and one of them failed.
  final RecentFilesOutcome outcome;
}

/// Recent files from an ordered list of sources: the first that has files
/// is shown, so files sent before stand in where the device offers none.
final class RecentFilesFallback {
  /// Creates the fallback over [sources], the preferred first.
  RecentFilesFallback(List<RecentFiles> sources)
    : sources = List.unmodifiable(sources);

  /// The sources, the preferred first.
  final List<RecentFiles> sources;

  /// Asks the sources one after another for a first page of up to [limit]
  /// files, until one has files.
  ///
  /// A source that throws counts as failed. Throws an [ArgumentError] for a
  /// [limit] that is not positive.
  Future<RecentFilesChoice> first({
    required int limit,
    FileSort sort = FileSort.date,
  }) async {
    if (limit <= 0) throw ArgumentError.value(limit, 'limit', 'not > 0');
    RecentFilesChoice? failure;
    for (final (index, source) in sources.indexed) {
      RecentFilesOutcome outcome;
      try {
        outcome = await source.page(limit: limit, sort: sort);
      } on Object catch (error, stackTrace) {
        outcome = FilesOp.reportRecents(
          source.kind,
          const RecentFilesOutcome.failed(code: 'threw'),
          error: error,
          stackTrace: stackTrace,
        );
      }
      final choice = RecentFilesChoice(source, outcome);
      switch (outcome) {
        case RecentFilesOutcome$Page():
          return FilesOp.reportChoice(choice, sources.length, index);
        case RecentFilesOutcome$Failed():
          failure ??= choice;
        case RecentFilesOutcome$Nothing():
      }
    }
    return FilesOp.reportChoice(
      failure ?? const RecentFilesChoice(null, RecentFilesOutcome.nothing()),
      sources.length,
    );
  }
}

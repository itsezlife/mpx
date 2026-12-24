import 'package:flutter/foundation.dart';
import 'package:mpx_library/mpx_library.dart';

/// The recent files a browser shows at its root.
@immutable
sealed class FileRecentsPhase {
  const FileRecentsPhase();

  /// Being read for the first time.
  const factory FileRecentsPhase.loading() = FileRecentsPhase$Loading;

  /// Files to show. They stay while the recent files are read again.
  const factory FileRecentsPhase.ready(
    List<IntakeFile> files, {
    required RecentFilesKind kind,
    bool hasMore,
    bool loadingMore,
  }) = FileRecentsPhase$Ready;

  /// No source has a file, or there is no source: the section is left out.
  const factory FileRecentsPhase.none() = FileRecentsPhase$None;

  /// The files could not be read: the section is left out.
  const factory FileRecentsPhase.failed() = FileRecentsPhase$Failed;
}

/// [FileRecentsPhase.loading].
final class FileRecentsPhase$Loading extends FileRecentsPhase {
  /// Creates the phase.
  const FileRecentsPhase$Loading();
}

/// [FileRecentsPhase.ready].
final class FileRecentsPhase$Ready extends FileRecentsPhase {
  /// Creates the phase.
  const FileRecentsPhase$Ready(
    this.files, {
    required this.kind,
    this.hasMore = false,
    this.loadingMore = false,
  });

  /// The files read so far, in the browser's sort; never empty.
  final List<IntakeFile> files;

  /// Where they are from.
  final RecentFilesKind kind;

  /// Whether files follow the ones read.
  final bool hasMore;

  /// Whether the next page is being read.
  final bool loadingMore;
}

/// [FileRecentsPhase.none].
final class FileRecentsPhase$None extends FileRecentsPhase {
  /// Creates the phase.
  const FileRecentsPhase$None();
}

/// [FileRecentsPhase.failed].
final class FileRecentsPhase$Failed extends FileRecentsPhase {
  /// Creates the phase.
  const FileRecentsPhase$Failed();
}

/// Reads the recent files of the first source that has any, by page.
///
/// A new reading replaces the one before, as `FileLevelReader`'s does. A
/// further page that fails ends the list: the files read stay.
final class FileRecentsReader extends ValueNotifier<FileRecentsPhase> {
  /// Creates the reader over [sources], the preferred first.
  FileRecentsReader(List<RecentFiles> sources, {required this.pageSize})
    : _fallback = RecentFilesFallback(sources),
      super(
        sources.isEmpty
            ? const FileRecentsPhase.none()
            : const FileRecentsPhase.loading(),
      );

  /// Files per page.
  final int pageSize;

  final RecentFilesFallback _fallback;
  int _reading = 0;
  RecentFiles? _source;
  FileCursor? _next;
  FileSort _sort = FileSort.date;

  /// Reads from the start by [sort].
  Future<void> read(FileSort sort) async {
    if (_fallback.sources.isEmpty) return;
    final reading = ++_reading;
    final RecentFilesChoice(:source, :outcome) = await _fallback.first(
      limit: pageSize,
      sort: sort,
    );
    if (reading != _reading) return;
    // Pages asked for while this was read go on with the old list.
    _reading++;
    _sort = sort;
    _source = source;
    _next = null;
    switch (outcome) {
      case final RecentFilesOutcome$Page page:
        if (source case final source?) _land(source.kind, page.sortedBy(sort));
      case RecentFilesOutcome$Nothing():
        value = const FileRecentsPhase.none();
      case RecentFilesOutcome$Failed():
        value = const FileRecentsPhase.failed();
    }
  }

  /// Reads the next page of up to [limit] files; nothing while one is being
  /// read or when none follows.
  Future<void> loadMore({int? limit}) async {
    if ((value, _source) case (
      FileRecentsPhase$Ready(:final files, loadingMore: false, hasMore: true),
      final source?,
    )) {
      await _readMore(source, files, limit ?? pageSize);
    }
  }

  Future<void> _readMore(
    RecentFiles source,
    List<IntakeFile> files,
    int limit,
  ) async {
    final reading = _reading;
    final kind = source.kind;
    value = FileRecentsPhase.ready(
      files,
      kind: kind,
      hasMore: true,
      loadingMore: true,
    );
    RecentFilesOutcome outcome;
    try {
      outcome = await source.page(limit: limit, cursor: _next, sort: _sort);
    } on Object catch (error, stackTrace) {
      outcome = FilesOp.reportRecents(
        kind,
        const RecentFilesOutcome.failed(code: 'threw'),
        error: error,
        stackTrace: stackTrace,
      );
    }
    if (reading != _reading) return;
    switch (outcome) {
      case RecentFilesOutcome$Page(files: final more, :final order):
        final all = [...files, ...more];
        // A source with an order of its own is sorted whole, not by page.
        _land(
          kind,
          RecentFilesOutcome$Page(
            order == _sort ? all : _sort.sorted(all),
            next: outcome.next,
          ),
        );
      case RecentFilesOutcome$Nothing() || RecentFilesOutcome$Failed():
        _land(kind, RecentFilesOutcome$Page(files));
    }
  }

  /// Drops every answer still to come.
  void close() => _reading++;

  void _land(RecentFilesKind kind, RecentFilesOutcome$Page page) {
    _next = page.next;
    value = FileRecentsPhase.ready(
      page.files,
      kind: kind,
      hasMore: page.next != null,
    );
  }
}

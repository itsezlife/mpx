import 'package:flutter/foundation.dart';
import 'package:mpx_library/src/files/file_cursor.dart';
import 'package:mpx_library/src/files/file_sort.dart';
import 'package:mpx_library/src/intake/file_intake.dart';

/// Where the files of a [RecentFiles] are from.
enum RecentFilesKind {
  /// Found on this device.
  local,

  /// Files the user sent before, which only the host knows.
  sent,
}

/// What asking a [RecentFiles] for a page gave.
@immutable
sealed class RecentFilesOutcome {
  const RecentFilesOutcome();

  /// A page of at least one file.
  const factory RecentFilesOutcome.page(
    List<IntakeFile> files, {
    FileSort? order,
    FileCursor? next,
  }) = RecentFilesOutcome$Page;

  /// There is no file (or no further one).
  const factory RecentFilesOutcome.nothing() = RecentFilesOutcome$Nothing;

  /// The files could not be read; [code] is the source's short error code,
  /// never a name or a path.
  const factory RecentFilesOutcome.failed({String? code}) =
      RecentFilesOutcome$Failed;
}

/// A [RecentFilesOutcome] with files.
final class RecentFilesOutcome$Page extends RecentFilesOutcome {
  /// Creates a page of [files].
  const RecentFilesOutcome$Page(this.files, {this.order, this.next});

  /// The files; never empty.
  final List<IntakeFile> files;

  /// The order the files are in, across the pages of one reading; null for
  /// an order of the source's own.
  final FileSort? order;

  /// Where the next page starts; null after the last one.
  final FileCursor? next;

  /// This page in the order of [sort]: itself when the source applied it,
  /// otherwise sorted here. Only this page: a reader that holds several
  /// sorts what it holds with [FileSort.sorted].
  RecentFilesOutcome$Page sortedBy(FileSort sort) => order == sort
      ? this
      : RecentFilesOutcome$Page(sort.sorted(files), order: sort, next: next);

  @override
  bool operator ==(Object other) =>
      other is RecentFilesOutcome$Page &&
      listEquals(other.files, files) &&
      other.order == order &&
      other.next == next;

  @override
  int get hashCode => Object.hash(Object.hashAll(files), order, next);

  @override
  String toString() => 'RecentFilesOutcome.page(${files.length})';
}

/// A [RecentFilesOutcome] without files.
final class RecentFilesOutcome$Nothing extends RecentFilesOutcome {
  /// Creates the outcome.
  const RecentFilesOutcome$Nothing();

  @override
  bool operator ==(Object other) => other is RecentFilesOutcome$Nothing;

  @override
  int get hashCode => (RecentFilesOutcome$Nothing).hashCode;

  @override
  String toString() => 'RecentFilesOutcome.nothing()';
}

/// A [RecentFilesOutcome] of a source that could not read.
final class RecentFilesOutcome$Failed extends RecentFilesOutcome {
  /// Creates the outcome.
  const RecentFilesOutcome$Failed({this.code});

  /// The source's short error code, when it gave one.
  final String? code;

  @override
  bool operator ==(Object other) =>
      other is RecentFilesOutcome$Failed && other.code == code;

  @override
  int get hashCode => Object.hash(RecentFilesOutcome$Failed, code);

  @override
  String toString() => 'RecentFilesOutcome.failed(${code ?? '?'})';
}

/// Files offered without browsing, by page.
///
/// Implementations: `PlatformRecentFiles` (the device's, on Android), the
/// host's own for files sent before, and `FakeRecentFiles` in
/// `testing.dart`; all meet `RecentFilesContract`. A `RecentFilesFallback`
/// puts several in order.
///
/// ## Contract
///
/// - A page without a cursor begins a reading; the cursor of a page goes on
///   with the same reading, asked for with the same sort. A reading gives
///   every file once.
/// - A page states its order: the sort asked for when the source applies it,
///   or null for the source's own (a server's, say), and then the reader
///   sorts. The order is one across a reading.
/// - Nothing to show and a failure are outcomes; [page] throws only an
///   [ArgumentError] for a limit that is not positive.
abstract interface class RecentFiles {
  /// Where the files are from.
  RecentFilesKind get kind;

  /// Up to [limit] files from [cursor] on, from the start without one, by
  /// [sort] when the source can.
  Future<RecentFilesOutcome> page({
    required int limit,
    FileCursor? cursor,
    FileSort sort = FileSort.date,
  });
}

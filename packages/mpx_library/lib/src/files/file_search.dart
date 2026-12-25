import 'package:flutter/foundation.dart';
import 'package:mpx_library/src/files/file_cursor.dart';
import 'package:mpx_library/src/intake/file_intake.dart';

/// What the user searches files for.
///
/// A value: equal queries ask for the same, so a reader drops an answer
/// whose query is no longer the current one.
@immutable
final class FileSearchQuery {
  /// The query of a [text] as typed; spaces around it do not count.
  FileSearchQuery(String text) : text = text.trim();

  /// The text to find, without spaces around it.
  final String text;

  /// Whether there is nothing to search for.
  bool get isEmpty => text.isEmpty;

  @override
  bool operator ==(Object other) =>
      other is FileSearchQuery && other.text == text;

  @override
  int get hashCode => text.hashCode;

  // The text is user content, and a value's string ends up in logs.
  @override
  String toString() => 'FileSearchQuery(${text.length})';
}

/// Files found, under a header the source names (a month, a place).
@immutable
final class FileSearchSection {
  /// Creates a section of [files].
  const FileSearchSection(this.header, this.files);

  /// The section's title, in the user's language.
  final String header;

  /// The files; never empty.
  final List<IntakeFile> files;

  @override
  bool operator ==(Object other) =>
      other is FileSearchSection &&
      other.header == header &&
      listEquals(other.files, files);

  @override
  int get hashCode => Object.hash(header, Object.hashAll(files));

  @override
  String toString() => 'FileSearchSection(${files.length})';
}

/// What a search gave.
@immutable
sealed class FileSearchOutcome {
  const FileSearchOutcome();

  /// A page of at least one section.
  const factory FileSearchOutcome.page(
    List<FileSearchSection> sections, {
    FileCursor? next,
  }) = FileSearchOutcome$Page;

  /// No file matches (or no further one).
  const factory FileSearchOutcome.nothing() = FileSearchOutcome$Nothing;

  /// The search did not run; [code] is the source's short error code, never
  /// the query or a name.
  const factory FileSearchOutcome.failed({String? code}) =
      FileSearchOutcome$Failed;
}

/// A [FileSearchOutcome] with files.
final class FileSearchOutcome$Page extends FileSearchOutcome {
  /// Creates a page of [sections].
  const FileSearchOutcome$Page(this.sections, {this.next});

  /// The sections, in the order to show them; never empty.
  final List<FileSearchSection> sections;

  /// Where the next page starts; null after the last one.
  final FileCursor? next;

  @override
  bool operator ==(Object other) =>
      other is FileSearchOutcome$Page &&
      listEquals(other.sections, sections) &&
      other.next == next;

  @override
  int get hashCode => Object.hash(Object.hashAll(sections), next);

  @override
  String toString() => 'FileSearchOutcome.page(${sections.length})';
}

/// A [FileSearchOutcome] without files.
final class FileSearchOutcome$Nothing extends FileSearchOutcome {
  /// Creates the outcome.
  const FileSearchOutcome$Nothing();

  @override
  bool operator ==(Object other) => other is FileSearchOutcome$Nothing;

  @override
  int get hashCode => (FileSearchOutcome$Nothing).hashCode;

  @override
  String toString() => 'FileSearchOutcome.nothing()';
}

/// A [FileSearchOutcome] of a search that did not run.
final class FileSearchOutcome$Failed extends FileSearchOutcome {
  /// Creates the outcome.
  const FileSearchOutcome$Failed({this.code});

  /// The source's short error code, when it gave one.
  final String? code;

  @override
  bool operator ==(Object other) =>
      other is FileSearchOutcome$Failed && other.code == code;

  @override
  int get hashCode => Object.hash(FileSearchOutcome$Failed, code);

  @override
  String toString() => 'FileSearchOutcome.failed(${code ?? '?'})';
}

/// The host's own search for files, beside the names on screen that a
/// `FileNameMatcher` finds: a server's, or an index the host keeps.
///
/// Implementations: the host's, and `FakeFileSearchSource` in
/// `testing.dart`; all meet `FileSearchContract`.
///
/// ## Contract
///
/// - A search without a cursor begins it; the cursor of a page goes on with
///   the same query. Every file comes once.
/// - A page may cut a section: the next page then begins with a section of
///   the same header, and the reader joins the two.
/// - No match and a failure are outcomes, not exceptions.
/// - Answers may come in any order: the reader drops one whose request is
///   not its latest. The source is never asked for an empty query.
abstract interface class FileSearchSource {
  /// The files of [query], from [cursor] on.
  Future<FileSearchOutcome> search(FileSearchQuery query, {FileCursor? cursor});
}

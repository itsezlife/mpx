import 'package:flutter/foundation.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/src/files/file_browser_glyph.dart';

/// A state a file browser shows in place of files.
@immutable
sealed class FileBrowserNotice {
  const FileBrowserNotice();

  /// No source has a recent file.
  const factory FileBrowserNotice.noFiles() = FileBrowserNotice$NoFiles;

  /// The folder is empty.
  const factory FileBrowserNotice.emptyFolder() = FileBrowserNotice$EmptyFolder;

  /// The search for [FileBrowserNotice$NoResults.query] found nothing.
  const factory FileBrowserNotice.noResults(String query) =
      FileBrowserNotice$NoResults;

  /// The host's search for [FileBrowserNotice$SearchFailed.query] did not
  /// run, and the browser's own files have no match.
  const factory FileBrowserNotice.searchFailed(String query) =
      FileBrowserNotice$SearchFailed;

  /// The root does not open.
  const factory FileBrowserNotice.noAccess(FileRootAccess access) =
      FileBrowserNotice$NoAccess;

  /// The stock picture.
  FileBrowserGlyph get glyph => switch (this) {
    FileBrowserNotice$NoFiles() ||
    FileBrowserNotice$EmptyFolder() => FileBrowserGlyph.noFiles,
    FileBrowserNotice$NoResults() ||
    FileBrowserNotice$SearchFailed() => FileBrowserGlyph.search,
    FileBrowserNotice$NoAccess() => FileBrowserGlyph.noAccess,
  };
}

/// [FileBrowserNotice.noFiles].
final class FileBrowserNotice$NoFiles extends FileBrowserNotice {
  /// Creates the notice.
  const FileBrowserNotice$NoFiles();
}

/// [FileBrowserNotice.emptyFolder].
final class FileBrowserNotice$EmptyFolder extends FileBrowserNotice {
  /// Creates the notice.
  const FileBrowserNotice$EmptyFolder();
}

/// [FileBrowserNotice.noResults].
final class FileBrowserNotice$NoResults extends FileBrowserNotice {
  /// Creates the notice.
  const FileBrowserNotice$NoResults(this.query);

  /// What was searched for.
  final String query;
}

/// [FileBrowserNotice.searchFailed].
final class FileBrowserNotice$SearchFailed extends FileBrowserNotice {
  /// Creates the notice.
  const FileBrowserNotice$SearchFailed(this.query);

  /// What was searched for.
  final String query;
}

/// [FileBrowserNotice.noAccess].
final class FileBrowserNotice$NoAccess extends FileBrowserNotice {
  /// Creates the notice.
  const FileBrowserNotice$NoAccess(this.access);

  /// Why.
  final FileRootAccess access;
}

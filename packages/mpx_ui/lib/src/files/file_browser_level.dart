import 'package:flutter/foundation.dart';
import 'package:mpx_library/mpx_library.dart';

/// What a folder's level shows.
@immutable
sealed class FileLevelPhase {
  const FileLevelPhase();

  /// Being read for the first time.
  const factory FileLevelPhase.loading() = FileLevelPhase$Loading;

  /// Entries to show. They stay while the level is read again.
  const factory FileLevelPhase.ready(
    List<FileEntry> entries, {
    required int total,
    bool loadingMore,
  }) = FileLevelPhase$Ready;

  /// Nothing in the folder.
  const factory FileLevelPhase.empty() = FileLevelPhase$Empty;

  /// Not listed. The browser goes back from such a level by itself, as soon
  /// as no level change runs.
  const factory FileLevelPhase.failed(FileSourceException failure) =
      FileLevelPhase$Failed;

  /// The root does not open: the user has not granted it
  /// ([FileRootAccess.needsGrant]) or refused ([FileRootAccess.denied]).
  const factory FileLevelPhase.noAccess(FileRootAccess access) =
      FileLevelPhase$NoAccess;
}

/// [FileLevelPhase.loading].
final class FileLevelPhase$Loading extends FileLevelPhase {
  /// Creates the phase.
  const FileLevelPhase$Loading();
}

/// [FileLevelPhase.ready].
final class FileLevelPhase$Ready extends FileLevelPhase {
  /// Creates the phase.
  const FileLevelPhase$Ready(
    this.entries, {
    required this.total,
    this.loadingMore = false,
  });

  /// The entries read so far, from the first; never empty.
  final List<FileEntry> entries;

  /// How many entries the level holds.
  final int total;

  /// Whether the next page is being read.
  final bool loadingMore;

  /// Whether entries follow the ones read.
  bool get hasMore => entries.length < total;
}

/// [FileLevelPhase.empty].
final class FileLevelPhase$Empty extends FileLevelPhase {
  /// Creates the phase.
  const FileLevelPhase$Empty();
}

/// [FileLevelPhase.failed].
final class FileLevelPhase$Failed extends FileLevelPhase {
  /// Creates the phase.
  const FileLevelPhase$Failed(this.failure);

  /// Why.
  final FileSourceException failure;
}

/// [FileLevelPhase.noAccess].
final class FileLevelPhase$NoAccess extends FileLevelPhase {
  /// Creates the phase.
  const FileLevelPhase$NoAccess(this.access);

  /// The root's access.
  final FileRootAccess access;
}

/// One level of a file browser's stack. The same object stands for the level
/// from entering it to leaving it, so it keeps what belongs to that visit.
sealed class FileBrowserLevel {
  FileBrowserLevel();

  /// The first level.
  factory FileBrowserLevel.root() = FileBrowserLevel$Root;

  /// A folder at [path] under [root].
  factory FileBrowserLevel.folder({
    required FileRoot root,
    required FolderPath path,
    required String? name,
    required ValueListenable<FileLevelPhase> phase,
  }) = FileBrowserLevel$Folder;

  /// The media library behind the gallery [root].
  factory FileBrowserLevel.gallery(FileRoot root) = FileBrowserLevel$Gallery;

  /// Whether this is the first level.
  bool get isRoot => switch (this) {
    FileBrowserLevel$Root() => true,
    FileBrowserLevel$Folder() || FileBrowserLevel$Gallery() => false,
  };

  /// How far the level's list is scrolled: written by the list as it
  /// scrolls, and where the list starts when it shows the level again.
  double scrollOffset = 0;
}

/// The first level: the roots, and the recent files under them.
final class FileBrowserLevel$Root extends FileBrowserLevel {}

/// A folder of a walked root, or that root itself.
final class FileBrowserLevel$Folder extends FileBrowserLevel {
  /// Describes the level at [path] under [root].
  FileBrowserLevel$Folder({
    required this.root,
    required this.path,
    required this.name,
    required this.phase,
  });

  /// The root the folder is under.
  final FileRoot root;

  /// Where it is under the root.
  final FolderPath path;

  /// The folder's name; null for a root the host names by its
  /// [FileRoot.kind].
  final String? name;

  /// What it shows.
  final ValueListenable<FileLevelPhase> phase;
}

/// The media library as a level. The library's own access and albums are
/// the business of what draws it.
final class FileBrowserLevel$Gallery extends FileBrowserLevel {
  /// Describes the level of [root].
  FileBrowserLevel$Gallery(this.root);

  /// The gallery root.
  final FileRoot root;
}

/// A level change while it runs: both levels are drawn, and taps wait.
@immutable
final class FileLevelChange {
  /// Describes a change.
  const FileLevelChange({
    required this.from,
    required this.to,
    required this.forward,
  });

  /// The level that leaves.
  final FileBrowserLevel from;

  /// The level that comes.
  final FileBrowserLevel to;

  /// Whether it goes into a level; false on the way back.
  final bool forward;
}

import 'package:meta/meta.dart';
import 'package:mpx_library/src/files/file_root.dart';
import 'package:mpx_library/src/intake/file_intake.dart';

/// Where a level is under its root. Opaque to everything but the source that
/// made it: a reader starts at [top] and goes on with the paths of folder
/// entries.
extension type const FolderPath(String value) {
  /// The root's first level.
  static const FolderPath top = FolderPath('');
}

/// One entry of a level: a folder to enter or a file to take.
@immutable
sealed class FileEntry {
  const FileEntry();

  /// A folder called [name] whose level is at [path] under the same root.
  const factory FileEntry.folder({
    required String name,
    required FolderPath path,
  }) = FileEntry$Folder;

  /// A [file], the same value a pick in the system dialog answers.
  const factory FileEntry.file(IntakeFile file) = FileEntry$File;

  /// The entry's name.
  String get name;
}

/// A [FileEntry] that is a folder.
final class FileEntry$Folder extends FileEntry {
  /// Describes a folder.
  const FileEntry$Folder({required this.name, required this.path});

  @override
  final String name;

  /// The folder's level under the root.
  final FolderPath path;

  @override
  bool operator ==(Object other) =>
      other is FileEntry$Folder && other.name == name && other.path == path;

  @override
  int get hashCode => Object.hash(FileEntry$Folder, name, path);

  @override
  String toString() => 'FileEntry.folder($name)';
}

/// A [FileEntry] that is a file.
final class FileEntry$File extends FileEntry {
  /// Wraps [file].
  const FileEntry$File(this.file);

  /// The file.
  final IntakeFile file;

  @override
  String get name => file.name;

  @override
  bool operator ==(Object other) =>
      other is FileEntry$File && other.file == file;

  @override
  int get hashCode => Object.hash(FileEntry$File, file);

  @override
  String toString() => 'FileEntry.file($file)';
}

/// A window of a level's entries, by offset: folders first, by name, then
/// files in the order asked for.
@immutable
final class FileLevelPage {
  /// Creates a page of [entries] that starts at [offset] of the level at
  /// [path] of [root], which held [total] entries when it was read.
  FileLevelPage({
    required this.root,
    required this.path,
    required this.offset,
    required List<FileEntry> entries,
    required this.total,
  }) : entries = List.unmodifiable(entries),
       assert(offset >= 0, 'A page offset is not negative.');

  /// The window of [limit] entries from [offset] on of a [level] read whole
  /// and already in order.
  ///
  /// Throws an [ArgumentError] for a negative [offset] or a [limit] that is
  /// not positive.
  factory FileLevelPage.window(
    List<FileEntry> level, {
    required FileRootId root,
    required FolderPath path,
    required int offset,
    required int limit,
  }) {
    checkWindow(offset: offset, limit: limit);
    return FileLevelPage(
      root: root,
      path: path,
      offset: offset,
      entries: level.skip(offset).take(limit).toList(),
      total: level.length,
    );
  }

  /// Throws an [ArgumentError] for a window no level has: a negative
  /// [offset], or a [limit] that is not positive.
  static void checkWindow({required int offset, required int limit}) {
    if (offset < 0) throw ArgumentError.value(offset, 'offset', 'negative');
    if (limit <= 0) throw ArgumentError.value(limit, 'limit', 'not > 0');
  }

  /// The root the level is of.
  final FileRootId root;

  /// The level.
  final FolderPath path;

  /// The position of the first entry in the level.
  final int offset;

  /// The entries, in the level's order; empty past the end.
  final List<FileEntry> entries;

  /// How many entries the level held when it was read.
  final int total;

  /// The offset of the entry after the last one.
  int get end => offset + entries.length;

  /// Whether no entry follows this page.
  bool get isLast => end >= total;

  @override
  String toString() => 'FileLevelPage(${root.value}, $offset..$end of $total)';
}

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mpx_library/src/files/file_entry.dart';
import 'package:mpx_library/src/files/file_root.dart';
import 'package:mpx_library/src/files/file_sort.dart';
import 'package:mpx_library/src/files/file_source.dart';
import 'package:mpx_library/src/files/files_op.dart';
import 'package:mpx_library/src/intake/file_intake.dart';
import 'package:mpx_library/src/intake/intake_kind.dart';

/// The entries of one folder, read with `dart:io` on a worker isolate: every
/// file is asked for its size and time, which takes long in a folder of
/// thousands.
abstract final class DirectoryListing {
  /// The entries of the folder at [path] as a level shows them in [sort]'s
  /// order; each folder entry's path is its name under [parent].
  ///
  /// An entry that cannot be read is left out. Throws a
  /// [FileSystemException] when the folder itself cannot be read.
  static Future<List<FileEntry>> read(
    String path, {
    required FileSort sort,
    FolderPath parent = FolderPath.top,
  }) async {
    final outcome = await compute(_read, (path, parent, sort));
    // Thrown on this side, so the caller's stack is in the trace.
    if (outcome.error case final error?) throw error;
    return outcome.entries;
  }

  static ({List<FileEntry> entries, FileSystemException? error}) _read(
    (String, FolderPath, FileSort) request,
  ) {
    final (path, parent, sort) = request;
    try {
      final entries = [
        for (final entity in Directory(path).listSync())
          ?_entryOf(entity, parent),
      ];
      return (entries: sort.arrange(entries), error: null);
    } on FileSystemException catch (error) {
      return (entries: const [], error: error);
    }
  }

  static FileEntry? _entryOf(FileSystemEntity entity, FolderPath parent) {
    final name = entity.path.split(Platform.pathSeparator).last;
    switch (entity) {
      case Directory():
        return FileEntry.folder(
          name: name,
          path: parent == FolderPath.top
              ? FolderPath(name)
              : FolderPath('${parent.value}/$name'),
        );
      case File():
        final stat = entity.statSync();
        if (stat.type != FileSystemEntityType.file) return null;
        return FileEntry.file(
          IntakeFile(
            source: IntakeSource.path(entity.path),
            name: name,
            size: stat.size,
            mimeType: IntakeKind.mimeOf(name),
            modified: stat.modified,
          ),
        );
      default:
        return null; // A broken link, a socket.
    }
  }
}

/// The levels of a walked root that is a folder on this device.
///
/// A level is read whole at its first window and the later windows are cut
/// from that reading, so a file added meanwhile moves nothing between two
/// pages. The last few readings are kept: a reader goes into a folder and
/// comes back to go on where it was.
final class DirectoryLevels {
  /// Lists under the folder at [directory] for [root].
  DirectoryLevels(this.root, this.directory);

  /// The root the levels are of.
  final FileRootId root;

  /// The absolute path of the root's folder.
  final String directory;

  static const int _maxReadings = 8;

  final Map<(FolderPath, FileSort), Future<List<FileEntry>>> _readings = {};

  /// Whether the root's folder is there.
  bool get exists => Directory(directory).existsSync();

  /// The window of the level at [path]; see `FileSource.page`.
  ///
  /// Throws a [FileRootUnavailable] when the root's folder is gone, and
  /// reports every outcome.
  Future<FileLevelPage> page(
    FolderPath path, {
    required int offset,
    required int limit,
    required FileSort sort,
  }) async {
    FileLevelPage.checkWindow(offset: offset, limit: limit);
    // A path the host kept or made up must not reach outside the root.
    final segments = path.value.split('/');
    if (path.value.startsWith('/') || segments.contains('..')) {
      throw FilesOp.reportFailure(FileLevelUnreadable(root, code: 'outside'));
    }
    final List<FileEntry> level;
    try {
      level = await _reading(path, sort, again: offset == 0);
    } on FileSystemException catch (error, stackTrace) {
      final errno = error.osError?.errorCode;
      throw FilesOp.reportFailure(
        exists
            ? FileLevelUnreadable(
                root,
                code: errno == null ? null : 'errno.$errno',
              )
            : FileRootUnavailable(root, FileRootAccess.gone),
        error: error,
        stackTrace: stackTrace,
      );
    }
    return FilesOp.reportPage(
      FileLevelPage.window(
        level,
        root: root,
        path: path,
        offset: offset,
        limit: limit,
      ),
    );
  }

  Future<List<FileEntry>> _reading(
    FolderPath path,
    FileSort sort, {
    required bool again,
  }) async {
    final key = (path, sort);
    final kept = _readings.remove(key);
    final reading = kept != null && !again
        ? kept
        : DirectoryListing.read(
            path == FolderPath.top ? directory : '$directory/${path.value}',
            sort: sort,
            parent: path,
          );
    // Put back as the newest; the oldest goes.
    _readings[key] = reading;
    if (_readings.length > _maxReadings) {
      unawaited(_readings.remove(_readings.keys.first));
    }
    try {
      return await reading;
    } on Object {
      _readings.removeWhere((_, kept) => identical(kept, reading));
      rethrow;
    }
  }
}

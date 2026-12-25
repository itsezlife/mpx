import 'dart:io';

import 'package:mpx_library/src/files/directory_levels.dart';
import 'package:mpx_library/src/files/file_cursor.dart';
import 'package:mpx_library/src/files/file_entry.dart';
import 'package:mpx_library/src/files/file_sort.dart';
import 'package:mpx_library/src/files/files_op.dart';
import 'package:mpx_library/src/files/recent_files.dart';
import 'package:mpx_library/src/intake/file_intake.dart';

typedef _Broken = ({String code, Object error, StackTrace stackTrace});

/// The [RecentFiles] of folders on this device: the files directly in them,
/// as one list.
///
/// The folders are read whole at the first page and the later pages are cut
/// from that reading. A folder that is not there, or that the system does
/// not let the app read, has no files; only a folder that breaks while read
/// is a failure, and only when no other one gave files.
final class FolderRecentFiles implements RecentFiles {
  /// Reads the folders [folders] answers, absolute paths, asked anew at each
  /// first page.
  FolderRecentFiles(this.folders);

  /// The folders to read.
  final Future<List<String>> Function() folders;

  // The reading the cursors go on with: the newest one.
  ({List<IntakeFile> files, FileSort sort})? _reading;

  static const int _notPermitted = 1; // EPERM
  static const int _notFound = 2; // ENOENT
  static const int _accessDenied = 13; // EACCES

  @override
  RecentFilesKind get kind => RecentFilesKind.local;

  @override
  Future<RecentFilesOutcome> page({
    required int limit,
    FileCursor? cursor,
    FileSort sort = FileSort.date,
  }) async {
    if (limit <= 0) throw ArgumentError.value(limit, 'limit', 'not > 0');
    final offset = cursor == null ? 0 : int.tryParse(cursor.value);
    if (offset == null || offset < 0) return _failed('badCursor');

    var reading = cursor == null ? null : _reading;
    if (reading == null || reading.sort != sort) {
      final (:files, :broken) = await _read(sort);
      if (broken case (
        :final code,
        :final error,
        :final stackTrace,
      ) when files.isEmpty) {
        return _failed(code, error: error, stackTrace: stackTrace);
      }
      reading = _reading = (files: files, sort: sort);
    }
    final files = reading.files.skip(offset).take(limit).toList();
    final end = offset + files.length;
    return FilesOp.reportRecents(
      kind,
      files.isEmpty
          ? const RecentFilesOutcome.nothing()
          : RecentFilesOutcome.page(
              List.unmodifiable(files),
              order: sort,
              next: end < reading.files.length ? FileCursor('$end') : null,
            ),
    );
  }

  RecentFilesOutcome _failed(
    String code, {
    Object? error,
    StackTrace? stackTrace,
  }) => FilesOp.reportRecents(
    kind,
    RecentFilesOutcome.failed(code: code),
    error: error,
    stackTrace: stackTrace,
  );

  // The files of every folder that could be read, and what the first one that
  // broke did it with.
  Future<({List<IntakeFile> files, _Broken? broken})> _read(
    FileSort sort,
  ) async {
    final paths = {...await folders()};
    final files = <IntakeFile>[];
    _Broken? broken;
    for (final path in paths) {
      try {
        for (final entry in await DirectoryListing.read(path, sort: sort)) {
          if (entry case FileEntry$File(:final file)) files.add(file);
        }
      } on FileSystemException catch (error, stackTrace) {
        switch (error.osError?.errorCode) {
          case _notPermitted || _notFound || _accessDenied:
            break;
          case final errno:
            broken ??= (
              code: errno == null ? 'failed' : 'errno.$errno',
              error: error,
              stackTrace: stackTrace,
            );
        }
      }
    }
    // One folder comes sorted already.
    return (
      files: paths.length > 1 ? sort.sorted(files) : files,
      broken: broken,
    );
  }
}

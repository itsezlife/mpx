import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/src/files/file_browser_level.dart';

/// Reads one folder's level by page and holds its phase.
///
/// Each reading from the start replaces the one before: an answer of an
/// older reading is dropped, and what the level showed stays until the new
/// one lands.
final class FileLevelReader extends ValueNotifier<FileLevelPhase> {
  /// Creates the reader of the level at [path] of [root].
  FileLevelReader({
    required this.source,
    required this.root,
    required this.path,
    required this.pageSize,
  }) : super(const FileLevelPhase.loading());

  /// The source asked.
  final FileSource source;

  /// The level's root.
  final FileRootId root;

  /// Where the level is under it.
  final FolderPath path;

  /// Entries per page.
  final int pageSize;

  int _reading = 0;
  FileSort _sort = FileSort.name;

  /// Whether the user is being asked for the root now.
  bool get isAsking => _asking;
  bool _asking = false;

  /// Reads the level from its start by [sort]; with [ask], asks the user for
  /// a root that needs a grant first.
  Future<void> read(FileSort sort, {bool ask = false}) async {
    final reading = ++_reading;
    final held = switch (value) {
      FileLevelPhase$Ready(:final entries) => entries.length,
      FileLevelPhase$Empty() => 0,
      FileLevelPhase$Loading() ||
      FileLevelPhase$Failed() ||
      FileLevelPhase$NoAccess() => null,
    };
    if (held == null) value = const FileLevelPhase.loading();
    await _guarded(reading, () async {
      if (ask && source.accessOf(root) == FileRootAccess.needsGrant) {
        _asking = true;
        try {
          await source.requestAccess(root);
        } finally {
          _asking = false;
        }
        if (reading != _reading) return;
      }
      final page = await source.page(
        root,
        path,
        offset: 0,
        // As much as was shown, so a list scrolled down keeps its place.
        limit: math.max(pageSize, held ?? 0),
        sort: sort,
      );
      if (reading != _reading) return;
      // Pages asked for while this was read go on with the old list.
      _reading++;
      _sort = sort;
      value = page.entries.isEmpty
          ? const FileLevelPhase.empty()
          : FileLevelPhase.ready(page.entries, total: page.total);
    });
  }

  /// Reads the next page of up to [limit] entries; nothing while one is
  /// being read or when none follows.
  Future<void> loadMore({int? limit}) async {
    if (value case FileLevelPhase$Ready(
      :final entries,
      :final total,
      loadingMore: false,
      hasMore: true,
    )) {
      await _readMore(entries, total, limit ?? pageSize);
    }
  }

  Future<void> _readMore(List<FileEntry> entries, int total, int limit) async {
    final reading = _reading;
    value = FileLevelPhase.ready(entries, total: total, loadingMore: true);
    await _guarded(reading, () async {
      final page = await source.page(
        root,
        path,
        offset: entries.length,
        limit: limit,
        sort: _sort,
      );
      if (reading != _reading) return;
      final read = [...entries, ...page.entries];
      value = FileLevelPhase.ready(
        read,
        // An empty page is the end, whatever the total said.
        total: page.entries.isEmpty ? read.length : page.total,
      );
    });
  }

  /// Drops every answer still to come: the level was left.
  void close() => _reading++;

  Future<void> _guarded(int reading, Future<void> Function() body) async {
    try {
      await body();
    } on FileSourceException catch (failure) {
      _fail(reading, failure);
    } on Object catch (error, stackTrace) {
      // Outside the source's contract. Only the type is told: a message may
      // name a path.
      _fail(
        reading,
        FilesOp.reportFailure(
          FileLevelUnreadable(root, code: 'threw.${error.runtimeType}'),
          error: error,
          stackTrace: stackTrace,
        ),
      );
    }
  }

  void _fail(int reading, FileSourceException failure) {
    if (reading != _reading) return;
    value = switch (failure) {
      FileRootUnavailable(
        access: final access &&
            (FileRootAccess.needsGrant || FileRootAccess.denied),
      ) =>
        FileLevelPhase.noAccess(access),
      _ => FileLevelPhase.failed(failure),
    };
  }
}

import 'package:flutter/foundation.dart';
import 'package:mpx_library/src/files/directory_levels.dart';
import 'package:mpx_library/src/files/file_entry.dart';
import 'package:mpx_library/src/files/file_root.dart';
import 'package:mpx_library/src/files/file_root_signals.dart';
import 'package:mpx_library/src/files/file_sort.dart';
import 'package:mpx_library/src/files/file_source.dart';
import 'package:mpx_library/src/files/files_op.dart';

/// A [FileSource] of one walked root over a folder the app can read: the
/// app's own folder, or any tree of the host's. Several join in a
/// `CombinedFileSource`.
///
/// The root is offered while its folder is there. Nothing watches the
/// folder: that it went is noticed when the roots or a page are read. Not
/// for the web, which has no folders.
final class DirectoryFileSource implements FileSource {
  /// Offers the folder at the absolute [path] as the root [id].
  DirectoryFileSource({
    required FileRootId id,
    required String path,
    FileRootKind kind = FileRootKind.host,
    String? name,
  }) : _root = FileRoot(
         id: id,
         kind: kind,
         reach: const FileReach.walked(),
         name: name,
       ),
       _levels = DirectoryLevels(id, path);

  final FileRoot _root;
  final DirectoryLevels _levels;
  final FileRootSignals _signals = FileRootSignals();

  // Null until the first look.
  bool? _there;

  @override
  Listenable get rootsChanged => _signals.list;

  @override
  Listenable changesOf(FileRootId root) => _signals.of(root);

  @override
  Future<List<FileRoot>> roots() async =>
      FilesOp.reportRoots(List.unmodifiable([if (_look()) _root]));

  @override
  FileRootAccess accessOf(FileRootId root) => root == _root.id && _there == true
      ? FileRootAccess.available
      : FileRootAccess.gone;

  @override
  Future<FileRootAccess> requestAccess(FileRootId root) async => accessOf(root);

  @override
  Future<FileLevelPage> page(
    FileRootId root,
    FolderPath path, {
    required int offset,
    required int limit,
    FileSort sort = FileSort.name,
  }) async {
    if (root != _root.id) {
      throw FilesOp.reportFailure(
        FileRootUnavailable(root, FileRootAccess.gone),
      );
    }
    try {
      return await _levels.page(path, offset: offset, limit: limit, sort: sort);
    } on FileRootUnavailable {
      _look();
      rethrow;
    }
  }

  @override
  Future<void> dispose() async => _signals.dispose();

  bool _look() {
    final there = _levels.exists;
    final before = _there;
    _there = there;
    if (before != null && before != there) {
      FilesOp.reportChange(_root.id, accessOf(_root.id));
      _signals
        ..notifyList()
        ..notify(_root.id);
    }
    return there;
  }
}

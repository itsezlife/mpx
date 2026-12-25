import 'package:flutter/foundation.dart';
import 'package:mpx_library/src/files/file_entry.dart';
import 'package:mpx_library/src/files/file_root.dart';
import 'package:mpx_library/src/files/file_root_signals.dart';
import 'package:mpx_library/src/files/file_sort.dart';
import 'package:mpx_library/src/files/file_source.dart';
import 'package:mpx_library/src/files/files_op.dart';

/// A [FileSource] over scripted roots and levels, for tests and demos. Meets
/// `FileSourceContract`.
///
/// Roots come and go with [addRoot] and [removeRoot], a level's entries are
/// [setLevel]'s in any order (the fake arranges them), and [setAccess] moves
/// a root's access as the system would. [hold] keeps pages waiting, to test
/// a level that is still loading.
final class FakeFileSource implements FileSource {
  final Map<FileRootId, FileRoot> _roots = {};
  final Map<FileRootId, FileRootAccess> _access = {};
  final Map<(FileRootId, FolderPath), List<FileEntry>> _levels = {};
  final Map<(FileRootId, FolderPath), String> _failures = {};
  final FileRootSignals _signals = FileRootSignals();

  /// What [requestAccess] leaves on a root that needs a grant.
  FileRootAccess grant = FileRootAccess.available;

  /// What a page asked for from now on waits for before it answers.
  Future<void>? hold;

  /// Every page asked for, in order.
  final List<({FileRootId root, FolderPath path, int offset, FileSort sort})>
  pageRequests = [];

  /// Every root the user was asked for, in order.
  final List<FileRootId> accessRequests = [];

  /// Offers [root] after the ones there, empty until [setLevel].
  void addRoot(
    FileRoot root, {
    FileRootAccess access = FileRootAccess.available,
  }) {
    _roots[root.id] = root;
    _access[root.id] = access;
    _signals
      ..notifyList()
      ..notify(root.id);
  }

  /// Takes [root] away, as a removed volume goes.
  void removeRoot(FileRootId root) {
    if (_roots.remove(root) == null) return;
    _access.remove(root);
    FilesOp.reportChange(root, FileRootAccess.gone);
    _signals
      ..notifyList()
      ..notify(root);
  }

  /// Moves the access of an offered [root].
  void setAccess(FileRootId root, FileRootAccess access) {
    if (!_roots.containsKey(root) || _access[root] == access) return;
    _access[root] = access;
    FilesOp.reportChange(root, access);
    _signals.notify(root);
  }

  /// Makes the level at [path] of [root] hold [entries], in any order.
  /// Notifies nothing, as a file written into a folder does not; see
  /// [replaceTree].
  void setLevel(FileRootId root, FolderPath path, List<FileEntry> entries) {
    _failures.remove((root, path));
    _levels[(root, path)] = List.of(entries);
  }

  /// Makes the level at [path] of [root] fail with [code].
  void failLevel(FileRootId root, FolderPath path, {String code = 'failed'}) =>
      _failures[(root, path)] = code;

  /// Tells the listeners of [root] that its tree was replaced.
  void replaceTree(FileRootId root) => _signals.notify(root);

  @override
  Listenable get rootsChanged => _signals.list;

  @override
  Listenable changesOf(FileRootId root) => _signals.of(root);

  @override
  Future<List<FileRoot>> roots() async =>
      FilesOp.reportRoots(List.unmodifiable(_roots.values));

  @override
  FileRootAccess accessOf(FileRootId root) =>
      _access[root] ?? FileRootAccess.gone;

  @override
  Future<FileRootAccess> requestAccess(FileRootId root) async {
    if (accessOf(root) != FileRootAccess.needsGrant) return accessOf(root);
    accessRequests.add(root);
    setAccess(root, grant);
    return FilesOp.reportRequest(root, accessOf(root));
  }

  @override
  Future<FileLevelPage> page(
    FileRootId root,
    FolderPath path, {
    required int offset,
    required int limit,
    FileSort sort = FileSort.name,
  }) async {
    FileLevelPage.checkWindow(offset: offset, limit: limit);
    pageRequests.add((root: root, path: path, offset: offset, sort: sort));
    if (hold case final hold?) await hold;
    final access = accessOf(root);
    if (access != FileRootAccess.available) {
      throw FilesOp.reportFailure(FileRootUnavailable(root, access));
    }
    if (_roots[root]?.reach != const FileReach.walked()) {
      throw UnsupportedError('${root.value} is not walked');
    }
    final level = _levels[(root, path)];
    final failure =
        _failures[(root, path)] ??
        (level == null && path != FolderPath.top ? 'missing' : null);
    if (failure != null) {
      throw FilesOp.reportFailure(FileLevelUnreadable(root, code: failure));
    }
    return FilesOp.reportPage(
      FileLevelPage.window(
        sort.arrange(level ?? const []),
        root: root,
        path: path,
        offset: offset,
        limit: limit,
      ),
    );
  }

  @override
  Future<void> dispose() async => _signals.dispose();
}

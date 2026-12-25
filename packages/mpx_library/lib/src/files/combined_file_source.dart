import 'package:flutter/foundation.dart';
import 'package:mpx_library/src/files/file_entry.dart';
import 'package:mpx_library/src/files/file_root.dart';
import 'package:mpx_library/src/files/file_sort.dart';
import 'package:mpx_library/src/files/file_source.dart';

/// Several file sources as one: the platform's beside a host's own trees.
///
/// The roots come in the order of the sources; when two offer the same id,
/// the first one's root is kept and the other is left out. Disposing it
/// disposes the sources it was given.
final class CombinedFileSource implements FileSource {
  /// Joins [sources].
  CombinedFileSource(List<FileSource> sources)
    : _sources = List.unmodifiable(sources);

  final List<FileSource> _sources;

  // Which source offered a root. Kept after the root goes, so a removed
  // volume is still asked of the source that knows it is gone.
  final Map<FileRootId, FileSource> _owners = {};

  @override
  late final Listenable rootsChanged = Listenable.merge([
    for (final source in _sources) source.rootsChanged,
  ]);

  @override
  Future<List<FileRoot>> roots() async {
    final lists = await Future.wait([
      for (final source in _sources) source.roots(),
    ]);
    final roots = <FileRootId, FileRoot>{};
    for (final (index, list) in lists.indexed) {
      for (final root in list) {
        if (roots.containsKey(root.id)) continue;
        roots[root.id] = root;
        _owners[root.id] = _sources[index];
      }
    }
    return List.unmodifiable(roots.values);
  }

  @override
  FileRootAccess accessOf(FileRootId root) =>
      _owners[root]?.accessOf(root) ?? FileRootAccess.gone;

  @override
  Future<FileRootAccess> requestAccess(FileRootId root) async =>
      await (await _ownerOf(root))?.requestAccess(root) ?? FileRootAccess.gone;

  @override
  Listenable changesOf(FileRootId root) =>
      _owners[root]?.changesOf(root) ??
      Listenable.merge([for (final source in _sources) source.changesOf(root)]);

  @override
  Future<FileLevelPage> page(
    FileRootId root,
    FolderPath path, {
    required int offset,
    required int limit,
    FileSort sort = FileSort.name,
  }) async {
    final owner = await _ownerOf(root);
    if (owner == null) throw FileRootUnavailable(root, FileRootAccess.gone);
    return owner.page(root, path, offset: offset, limit: limit, sort: sort);
  }

  @override
  Future<void> dispose() async {
    await Future.wait([for (final source in _sources) source.dispose()]);
  }

  // A page may be asked for before the roots were read (a restored level).
  Future<FileSource?> _ownerOf(FileRootId root) async {
    if (!_owners.containsKey(root)) await roots();
    return _owners[root];
  }
}

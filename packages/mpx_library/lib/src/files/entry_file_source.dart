import 'package:flutter/foundation.dart';
import 'package:mpx_library/src/files/file_entry.dart';
import 'package:mpx_library/src/files/file_root.dart';
import 'package:mpx_library/src/files/file_root_signals.dart';
import 'package:mpx_library/src/files/file_sort.dart';
import 'package:mpx_library/src/files/file_source.dart';
import 'package:mpx_library/src/files/files_op.dart';

/// A [FileSource] of fixed roots that are only entry points: the gallery and
/// the system picker. None is walked, so none has a level, and none changes.
final class EntryFileSource implements FileSource {
  /// Offers [roots], none of them walked.
  EntryFileSource(List<FileRoot> roots)
    : assert(
        roots.every((root) => root.reach is! FileReach$Walked),
        'An entry point has no levels to list.',
      ),
      _roots = List.unmodifiable(roots);

  final List<FileRoot> _roots;
  final FileRootSignals _signals = FileRootSignals();

  @override
  Listenable get rootsChanged => _signals.list;

  @override
  Listenable changesOf(FileRootId root) => _signals.of(root);

  @override
  Future<List<FileRoot>> roots() async => FilesOp.reportRoots(_roots);

  @override
  FileRootAccess accessOf(FileRootId root) =>
      _roots.any((offered) => offered.id == root)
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
    if (accessOf(root) == FileRootAccess.available) {
      throw UnsupportedError('${root.value} is not walked');
    }
    throw FilesOp.reportFailure(FileRootUnavailable(root, FileRootAccess.gone));
  }

  @override
  Future<void> dispose() async => _signals.dispose();
}

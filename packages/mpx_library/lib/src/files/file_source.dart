import 'package:flutter/foundation.dart';
import 'package:mpx_library/src/files/file_entry.dart';
import 'package:mpx_library/src/files/file_root.dart';
import 'package:mpx_library/src/files/file_sort.dart';

/// Why a level was not listed.
sealed class FileSourceException implements Exception {
  const FileSourceException(this.root);

  /// The root does not open: its access is [access].
  const factory FileSourceException.rootUnavailable(
    FileRootId root,
    FileRootAccess access,
  ) = FileRootUnavailable;

  /// The root opens and the level does not; [code] is the platform's.
  const factory FileSourceException.levelUnreadable(
    FileRootId root, {
    String? code,
  }) = FileLevelUnreadable;

  /// The root asked.
  final FileRootId root;
}

/// The root does not open: its [access] is not
/// [FileRootAccess.available].
final class FileRootUnavailable extends FileSourceException {
  /// Creates the error for [root].
  const FileRootUnavailable(super.root, this.access);

  /// The root's access.
  final FileRootAccess access;

  @override
  String toString() => 'FileRootUnavailable(${root.value}, ${access.name})';
}

/// The root opens and the level does not: it is not there, or the system
/// refuses it.
final class FileLevelUnreadable extends FileSourceException {
  /// Creates the error for a level of [root].
  const FileLevelUnreadable(super.root, {this.code});

  /// The platform's short error code, when it gave one. Never a path.
  final String? code;

  @override
  String toString() => 'FileLevelUnreadable(${root.value}, ${code ?? '?'})';
}

/// The files a user can browse inside the app: the roots on offer, the
/// levels of the walked ones, and whether each root opens.
///
/// Implementations: `PlatformFileSource` (the device's), a
/// `DirectoryFileSource` over a folder the host names, a
/// `CombinedFileSource` that joins several, and `FakeFileSource` in
/// `testing.dart`; all meet `FileSourceContract`. A host with a tree of its
/// own implements it.
///
/// ## Contract
///
/// - [roots] reads the roots afresh and does not fail: a root that cannot be
///   read now is left out. Their ids are distinct.
/// - [accessOf] is what the last read knew, and [FileRootAccess.gone] for a
///   root that is not offered. Nothing is asked before [requestAccess].
/// - [page] is a window by offset. The window at offset 0 reads the level;
///   later windows go on with what it read, so consecutive pages are
///   gap-free and without duplicates. An offset at or past the end gives an
///   empty page. Folders come first, by name; hidden entries are left out.
/// - [page] fails with [FileRootUnavailable] unless the root is
///   [FileRootAccess.available], with [FileLevelUnreadable] when only the
///   level does not open, and with an [UnsupportedError] for a root that is
///   not [FileReach.walked].
/// - A root's [changesOf] notifies when its access changed or its tree was
///   replaced (a volume mounted or removed): levels read before are stale.
///   A file written into a folder is not reported.
abstract interface class FileSource {
  /// The roots on offer, in the order to show them.
  Future<List<FileRoot>> roots();

  /// Notifies when [roots] would answer differently: a volume came or went,
  /// or a root's reach changed.
  Listenable get rootsChanged;

  /// Whether [root] opens now.
  FileRootAccess accessOf(FileRootId root);

  /// Asks the user for [root] when it is [FileRootAccess.needsGrant];
  /// otherwise changes nothing. Completes with the access after it.
  Future<FileRootAccess> requestAccess(FileRootId root);

  /// Notifies when [root]'s access or its tree changed. A root that is not
  /// offered yet, or no more, can be listened to.
  Listenable changesOf(FileRootId root);

  /// Up to [limit] entries of the level at [path] of [root], from [offset]
  /// on, its files in the order of [sort].
  ///
  /// [offset] is not negative and [limit] is positive.
  Future<FileLevelPage> page(
    FileRootId root,
    FolderPath path, {
    required int offset,
    required int limit,
    FileSort sort = FileSort.name,
  });

  /// Stops observing and releases what the source holds. Idempotent.
  Future<void> dispose();
}

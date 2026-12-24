import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_library/src/files/file_entry.dart';
import 'package:mpx_library/src/files/file_root.dart';
import 'package:mpx_library/src/files/file_source.dart';

/// The diagnostics operations of the file sources, category `files`.
///
/// No field carries user content: no file, folder or volume name and no
/// path. A root goes by its `FileRootId`, a platform error by its code.
enum FilesOp implements DiagnosticOp {
  /// A source read its roots (debug; `roots`, `walked`: how many of them are
  /// walked).
  rootsListed,

  /// The platform did not tell its storage, so its roots are left out
  /// (warning; `code`).
  rootsFailed,

  /// A root's access changed (info; `root`, `access`).
  rootChanged,

  /// The user was asked for a root (info; `root`, `result`: the access
  /// after it).
  accessRequested,

  /// A page of a level was read (debug; `root`, `offset`, `count`,
  /// `total`).
  levelListed,

  /// A page of a level was not read (warning; `root`, `reason`: the root's
  /// access, or `unreadable` with the platform's `code` when it gave one).
  levelFailed;

  @override
  String get category => 'files';

  /// Reports [roots] as read, and answers them.
  static List<FileRoot> reportRoots(List<FileRoot> roots) {
    MpxDiagnostics.current.emit(
      MpxEventLevel.debug,
      rootsListed,
      fields: () => {
        'roots': roots.length,
        'walked': roots
            .where((root) => root.reach == const FileReach.walked())
            .length,
      },
    );
    return roots;
  }

  /// Reports that the platform's storage was not told, for [code].
  static void reportRootsFailure(String code) => MpxDiagnostics.current.emit(
    MpxEventLevel.warning,
    rootsFailed,
    fields: () => {'code': MpxEvent.clip(code)},
  );

  /// Reports the new [access] of [root].
  static void reportChange(FileRootId root, FileRootAccess access) =>
      MpxDiagnostics.current.emit(
        MpxEventLevel.info,
        rootChanged,
        fields: () => {
          'root': MpxEvent.clip(root.value),
          'access': access.name,
        },
      );

  /// Reports what asking for [root] left, and answers it.
  static FileRootAccess reportRequest(FileRootId root, FileRootAccess result) {
    MpxDiagnostics.current.emit(
      MpxEventLevel.info,
      accessRequested,
      fields: () => {'root': MpxEvent.clip(root.value), 'result': result.name},
    );
    return result;
  }

  /// Reports [page] as read, and answers it.
  static FileLevelPage reportPage(FileLevelPage page) {
    MpxDiagnostics.current.emit(
      MpxEventLevel.debug,
      levelListed,
      fields: () => {
        'root': MpxEvent.clip(page.root.value),
        'offset': page.offset,
        'count': page.entries.length,
        'total': page.total,
      },
    );
    return page;
  }

  /// Reports [failure] of a page, and answers it for the caller to throw.
  static FileSourceException reportFailure(FileSourceException failure) {
    MpxDiagnostics.current.emit(
      MpxEventLevel.warning,
      levelFailed,
      fields: () => {
        'root': MpxEvent.clip(failure.root.value),
        ...switch (failure) {
          FileRootUnavailable(:final access) => {'reason': access.name},
          FileLevelUnreadable(:final code) => {
            'reason': 'unreadable',
            if (code != null) 'code': MpxEvent.clip(code),
          },
        },
      },
    );
    return failure;
  }
}

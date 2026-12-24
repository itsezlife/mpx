import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_library/src/files/file_entry.dart';
import 'package:mpx_library/src/files/file_root.dart';
import 'package:mpx_library/src/files/file_source.dart';
import 'package:mpx_library/src/files/recent_files.dart';
import 'package:mpx_library/src/files/recent_files_fallback.dart';
import 'package:mpx_library/src/save/save_error_summary.dart';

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
  levelFailed,

  /// A recent files source was read (debug; `kind`: `local` or `sent`,
  /// `count`, `more`: whether a page follows).
  recentsListed,

  /// A recent files source was not read (warning; `kind`, and its `code`
  /// when it gave one: `threw` for a source that threw).
  recentsFailed,

  /// A fallback settled on a source (debug; `sources`: how many it has,
  /// `index` of the one whose files it took, `result`:
  /// `page`, `nothing` or `failed`).
  recentsChosen;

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

  /// Reports that the platform's storage was not told, for [code]. An [error]
  /// goes by its type and code, never its message.
  static void reportRootsFailure(
    String code, {
    Object? error,
    StackTrace? stackTrace,
  }) => MpxDiagnostics.current.emit(
    MpxEventLevel.warning,
    rootsFailed,
    fields: () => {'code': MpxEvent.clip(code)},
    error: _summaryOf(error),
    stackTrace: stackTrace,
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
  /// The [error] behind it goes by its type and code, never its message.
  static FileSourceException reportFailure(
    FileSourceException failure, {
    Object? error,
    StackTrace? stackTrace,
  }) {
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
      error: _summaryOf(error),
      stackTrace: stackTrace,
    );
    return failure;
  }

  /// Reports what a page of a [kind] source gave, and answers it. An [error]
  /// goes by its type and code, never its message.
  static RecentFilesOutcome reportRecents(
    RecentFilesKind kind,
    RecentFilesOutcome outcome, {
    Object? error,
    StackTrace? stackTrace,
  }) {
    void listed({required int count, required bool more}) =>
        MpxDiagnostics.current.emit(
          MpxEventLevel.debug,
          recentsListed,
          fields: () => {'kind': kind.name, 'count': count, 'more': more},
        );
    switch (outcome) {
      case RecentFilesOutcome$Page(:final files, :final next):
        listed(count: files.length, more: next != null);
      case RecentFilesOutcome$Nothing():
        listed(count: 0, more: false);
      case RecentFilesOutcome$Failed(:final code):
        MpxDiagnostics.current.emit(
          MpxEventLevel.warning,
          recentsFailed,
          fields: () => {
            'kind': kind.name,
            if (code != null) 'code': MpxEvent.clip(code),
          },
          error: _summaryOf(error),
          stackTrace: stackTrace,
        );
    }
    return outcome;
  }

  static SaveErrorSummary? _summaryOf(Object? error) => switch (error) {
    null => null,
    final error => SaveErrorSummary.of(error),
  };

  /// Reports the [choice] of a fallback over [sources] sources, from the one
  /// at [index], and answers it.
  static RecentFilesChoice reportChoice(
    RecentFilesChoice choice,
    int sources, [
    int? index,
  ]) {
    MpxDiagnostics.current.emit(
      MpxEventLevel.debug,
      recentsChosen,
      fields: () => {
        'sources': sources,
        'index': ?index,
        'result': switch (choice.outcome) {
          RecentFilesOutcome$Page() => 'page',
          RecentFilesOutcome$Nothing() => 'nothing',
          RecentFilesOutcome$Failed() => 'failed',
        },
      },
    );
    return choice;
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_library/mpx_library.dart';

/// The diagnostics operations of the file browser, category `browser`. What
/// its sources read is reported by them (`FilesOp`).
///
/// No field carries user content: no query, no file name and no path.
enum FileBrowserOp implements DiagnosticOp {
  /// The host's search source answered (debug; `length` of the query, `more`:
  /// whether it was asked for a further page, `result`: `page`, `nothing` or
  /// `stale`, and for a page its `sections` and `count` of files).
  searched,

  /// The host's search source did not answer (warning; `length`, `more`, and
  /// its `code` when it gave one: `threw.` and the error's type for a source
  /// that threw).
  searchFailed,

  /// The system file picker returned (debug; `count` of files, `taken`,
  /// `refused`; all zero when it was dismissed).
  systemPicked,

  /// The system file picker did not open (warning; `code`: the platform's,
  /// or the error's type).
  systemPickFailed;

  @override
  String get category => 'browser';

  /// Reports the [outcome] of a search for [query]; [stale] when the user
  /// had moved on and it was dropped. [stackTrace] is that of a source that
  /// threw.
  @internal
  static void reportSearch(
    FileSearchQuery query,
    FileSearchOutcome outcome, {
    required bool more,
    required bool stale,
    StackTrace? stackTrace,
  }) {
    final length = query.text.length;
    switch (outcome) {
      case FileSearchOutcome$Failed(:final code):
        MpxDiagnostics.current.emit(
          MpxEventLevel.warning,
          searchFailed,
          fields: () => {
            'length': length,
            'more': more,
            if (code != null) 'code': MpxEvent.clip(code),
          },
          stackTrace: stackTrace,
        );
      case FileSearchOutcome$Page() || FileSearchOutcome$Nothing():
        MpxDiagnostics.current.emit(
          MpxEventLevel.debug,
          searched,
          fields: () => {
            'length': length,
            'more': more,
            ...switch (outcome) {
              _ when stale => {'result': 'stale'},
              FileSearchOutcome$Page(:final sections) => {
                'result': 'page',
                'sections': sections.length,
                'count': sections.fold<int>(
                  0,
                  (sum, s) => sum + s.files.length,
                ),
              },
              _ => {'result': 'nothing'},
            },
          },
        );
    }
  }

  /// Reports what became of the files the system picker returned.
  @internal
  static void reportSystemPick({required int taken, required int refused}) =>
      MpxDiagnostics.current.emit(
        MpxEventLevel.debug,
        systemPicked,
        fields: () => {
          'count': taken + refused,
          'taken': taken,
          'refused': refused,
        },
      );

  /// Reports that the system picker failed with [error]; its message stays
  /// out, since it may name a path.
  @internal
  static void reportSystemPickFailure(Object error, StackTrace stackTrace) =>
      MpxDiagnostics.current.emit(
        MpxEventLevel.warning,
        systemPickFailed,
        fields: () => {
          'code': MpxEvent.clip(switch (error) {
            PlatformException(:final code) => code,
            _ => '${error.runtimeType}',
          }),
        },
        stackTrace: stackTrace,
      );
}

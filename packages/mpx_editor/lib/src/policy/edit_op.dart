import 'dart:async';

import 'package:mpx_core/mpx_core.dart';

/// The editor's diagnostics operations, category `edit`: what went wrong, also
/// where the edit goes on as if nothing had.
///
/// | Op | Level | `what` |
/// | --- | --- | --- |
/// | [notOpened] | error | `session`, `item`, `video` |
/// | [notFinished] | error | `session`, `photo`, `video` |
/// | [animationNotEncoded] | warning | |
/// | [fileNotDeleted] | warning | |
/// | [memoryFailed] | warning | `brushes`, `quality`, `colour` |
/// | [subjectsNotSought] | warning | |
/// | [hostFailed] | warning | `frame`, `face`, `cover` |
enum EditOp implements DiagnosticOp {
  /// What was to be edited could not be read; the user is told.
  notOpened(MpxEventLevel.error),

  /// The files of an edit could not be made; the user is told and goes on
  /// editing.
  notFinished(MpxEventLevel.error),

  /// An animation could not be written; the result is a still.
  animationNotEncoded(MpxEventLevel.warning),

  /// The files of an edit nobody keeps could not be deleted; the host's sweep
  /// finds them.
  fileNotDeleted(MpxEventLevel.warning),

  /// A choice could not be read from the host's memory, or kept there.
  memoryFailed(MpxEventLevel.warning),

  /// The search for subjects to cut out failed; the mask is worked by hand.
  subjectsNotSought(MpxEventLevel.warning),

  /// Something the host was asked for failed: a frame of its content, its look
  /// for a face, its cover picker.
  hostFailed(MpxEventLevel.warning);

  const EditOp(this.level);

  /// How bad it is.
  final MpxEventLevel level;

  @override
  String get category => 'edit';

  /// Reports [error] as this operation. [what] is a word of the table above.
  void report(Object error, StackTrace stackTrace, {String? what}) =>
      MpxDiagnostics.current.emit(
        level,
        this,
        fields: what == null ? null : () => {'what': what},
        error: error,
        stackTrace: stackTrace,
      );

  /// What [call] answers; null when it fails, which is reported and must not
  /// stop an edit.
  Future<T?> guard<T>(FutureOr<T?> Function() call, {String? what}) async {
    try {
      return await call();
    } on Object catch (error, stackTrace) {
      report(error, stackTrace, what: what);
      return null;
    }
  }
}

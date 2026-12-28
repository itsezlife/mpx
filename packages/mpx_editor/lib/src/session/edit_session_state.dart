import 'package:flutter/foundation.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/session/edit_mode.dart';
import 'package:mpx_editor/src/session/edit_result.dart';

/// Where a session stands, for the controls around the picture. What is
/// edited is `EditSession.recipe`, which changes with every move of a finger;
/// this does not.
@immutable
sealed class EditSessionState {
  const EditSessionState();
}

/// The original and the saved edit are being read.
final class EditSessionState$Loading extends EditSessionState {
  /// Creates the state.
  const EditSessionState$Loading();

  @override
  bool operator ==(Object other) => other is EditSessionState$Loading;

  @override
  int get hashCode => (EditSessionState$Loading).hashCode;

  @override
  String toString() => 'loading';
}

/// The user edits, or may.
final class EditSessionState$Editing extends EditSessionState {
  /// Creates the state.
  const EditSessionState$Editing({
    this.tool,
    this.canUndo = false,
    this.canRedo = false,
    this.isBusy = false,
    this.hasChanges = false,
    this.hasToolChanges = false,
    this.failure,
  });

  /// The tool the user is in; null outside of them.
  final EditTool? tool;

  /// Whether there is a step to undo now, as far as the policy lets undo go.
  final bool canUndo;

  /// Whether there is a step to redo now.
  final bool canRedo;

  /// Whether a gesture runs, something moves to its place, or the host was
  /// asked for content: finishing, entering and accepting a tool are refused
  /// meanwhile.
  final bool isBusy;

  /// Whether the edit differs from the one the session opened with. A gesture
  /// in progress counts.
  final bool hasChanges;

  /// Whether it differs from the one the [tool] was entered with; false
  /// outside of a tool.
  final bool hasToolChanges;

  /// Why finishing failed, until the next step, tool or attempt: an
  /// `EditRenderFailed`, a `PixelEncodeFailed`, or the files' own error.
  final Object? failure;

  /// The mode of the [tool].
  EditMode? get mode => tool == null ? null : EditMode.of(tool!);

  @override
  bool operator ==(Object other) =>
      other is EditSessionState$Editing &&
      other.tool == tool &&
      other.canUndo == canUndo &&
      other.canRedo == canRedo &&
      other.isBusy == isBusy &&
      other.hasChanges == hasChanges &&
      other.hasToolChanges == hasToolChanges &&
      other.failure == failure;

  @override
  int get hashCode => Object.hash(
    tool,
    canUndo,
    canRedo,
    isBusy,
    hasChanges,
    hasToolChanges,
    failure,
  );

  @override
  String toString() =>
      'editing(${tool?.name}, canUndo: $canUndo, canRedo: $canRedo, '
      'isBusy: $isBusy, hasChanges: $hasChanges, '
      'hasToolChanges: $hasToolChanges, failure: $failure)';
}

/// The result is being made.
final class EditSessionState$Finishing extends EditSessionState {
  /// Creates the state.
  const EditSessionState$Finishing([this.progress = 0]);

  /// From 0 to 1, in stages.
  final double progress;

  @override
  bool operator ==(Object other) =>
      other is EditSessionState$Finishing && other.progress == progress;

  @override
  int get hashCode => Object.hash(EditSessionState$Finishing, progress);

  @override
  String toString() => 'finishing($progress)';
}

/// It is over.
final class EditSessionState$Closed extends EditSessionState {
  /// Creates the state.
  const EditSessionState$Closed([this.result]);

  /// What came of it; null when it was discarded, or finished with nothing
  /// changed.
  final EditResult? result;

  @override
  bool operator ==(Object other) =>
      other is EditSessionState$Closed && identical(other.result, result);

  @override
  int get hashCode => Object.hash(EditSessionState$Closed, result);

  @override
  String toString() => 'closed($result)';
}

/// The original could not be opened.
final class EditSessionState$Failed extends EditSessionState {
  /// Creates the state.
  const EditSessionState$Failed(this.error);

  /// Why: an `EditRenderFailed` for a source nothing can read.
  final Object error;

  @override
  bool operator ==(Object other) =>
      other is EditSessionState$Failed && other.error == error;

  @override
  int get hashCode => Object.hash(EditSessionState$Failed, error);

  @override
  String toString() => 'failed($error)';
}

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/video/video.dart';

/// A short word to the user on the surface's own host, over its bars. The
/// skin finds the words.
@immutable
sealed class EditNotice {
  const EditNotice();

  /// A [text] of the host's or a skin's.
  const factory EditNotice.text(String text) = EditNotice$Text;
}

/// See [EditNotice.text].
final class EditNotice$Text extends EditNotice {
  /// Creates the notice.
  const EditNotice$Text(this.text);

  /// What it says.
  final String text;

  @override
  bool operator ==(Object other) =>
      other is EditNotice$Text && other.text == text;

  @override
  int get hashCode => Object.hash(EditNotice$Text, text);
}

/// The item could not be opened, so there is no surface: for a host's page
/// that tells it itself.
final class EditNotice$NotOpened extends EditNotice {
  /// Creates the notice.
  const EditNotice$NotOpened(this.error);

  /// Why.
  final Object error;

  @override
  bool operator ==(Object other) =>
      other is EditNotice$NotOpened && other.error == error;

  @override
  int get hashCode => Object.hash(EditNotice$NotOpened, error);
}

/// The saved edit could not be opened: the original is there without it.
final class EditNotice$NotRestored extends EditNotice {
  /// Creates the notice.
  const EditNotice$NotRestored(this.cause);

  /// What came of reading it.
  final RestoredRecipe cause;

  @override
  bool operator ==(Object other) =>
      other is EditNotice$NotRestored && other.cause == cause;

  @override
  int get hashCode => Object.hash(EditNotice$NotRestored, cause);
}

/// An edit has no files: making them failed, and it is still there, or it was
/// lost with its page ([EditLeftOpen]).
final class EditNotice$NotFinished extends EditNotice {
  /// Creates the notice.
  const EditNotice$NotFinished(this.error);

  /// Why: `EditSessionState$Editing.failure`, or an [EditLeftOpen].
  final Object error;

  @override
  bool operator ==(Object other) =>
      other is EditNotice$NotFinished && other.error == error;

  @override
  int get hashCode => Object.hash(EditNotice$NotFinished, error);
}

/// Why an edit was not finished: its page went while the user was in a tool.
///
/// What was done in a tool counts once the tool is accepted. A page that goes
/// first takes it along, as leaving the tool without accepting it does.
final class EditLeftOpen implements Exception {
  /// Creates the reason.
  const EditLeftOpen();

  @override
  String toString() => 'EditLeftOpen: the page went while a tool was open';
}

/// Nothing more can be drawn, or erased from a cutout: the policy's most
/// strokes and shapes are there.
final class EditNotice$PaintFull extends EditNotice {
  /// Creates the notice.
  const EditNotice$PaintFull();

  @override
  bool operator ==(Object other) => other is EditNotice$PaintFull;

  @override
  int get hashCode => (EditNotice$PaintFull).hashCode;
}

/// The object the user tapped could not be cut out; it can be tapped again.
final class EditNotice$NotCutOut extends EditNotice {
  /// Creates the notice.
  const EditNotice$NotCutOut();

  @override
  bool operator ==(Object other) => other is EditNotice$NotCutOut;

  @override
  int get hashCode => (EditNotice$NotCutOut).hashCode;
}

/// The video cannot be finished as it is.
final class EditNotice$VideoRefused extends EditNotice {
  /// Creates the notice.
  const EditNotice$VideoRefused(this.refusal);

  /// Why.
  final VideoEditRefusal refusal;

  @override
  bool operator ==(Object other) =>
      other is EditNotice$VideoRefused && other.refusal == refusal;

  @override
  int get hashCode => Object.hash(EditNotice$VideoRefused, refusal);
}

/// The edit is finished, and something the user saw moving is not in it as it
/// was: `EditResult.motionLoss`. The surface is closed by then, so whoever
/// takes the result shows it.
final class EditNotice$MotionLost extends EditNotice {
  /// Creates the notice.
  const EditNotice$MotionLost(this.loss);

  /// What was lost.
  final MotionLoss loss;

  @override
  bool operator ==(Object other) =>
      other is EditNotice$MotionLost && other.loss == loss;

  @override
  int get hashCode => Object.hash(EditNotice$MotionLost, loss);
}

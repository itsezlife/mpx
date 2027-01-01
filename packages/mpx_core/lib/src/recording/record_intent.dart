import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/recording/record_phase.dart';
import 'package:mpx_core/src/recording/record_session.dart';
import 'package:mpx_core/src/recording/record_skin_policy.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';

/// What a gesture or a key asks for: an intent of the [RecordSession], or
/// something only the control can do ([isForControl]).
@immutable
sealed class RecordIntent {
  const RecordIntent();

  /// [RecordSession.start].
  const factory RecordIntent.start() = RecordIntent$Start;

  /// [RecordSession.lock].
  const factory RecordIntent.lock() = RecordIntent$Lock;

  /// [RecordSession.resume].
  const factory RecordIntent.resume() = RecordIntent$Resume;

  /// [RecordSession.pause].
  const factory RecordIntent.pause() = RecordIntent$Pause;

  /// [RecordSession.dictate].
  const factory RecordIntent.dictate() = RecordIntent$Dictate;

  /// [RecordSession.keepText].
  const factory RecordIntent.keepText() = RecordIntent$KeepText;

  /// [RecordSession.sendText].
  const factory RecordIntent.sendText() = RecordIntent$SendText;

  /// [RecordSession.skipLastWords].
  const factory RecordIntent.skipLastWords() = RecordIntent$SkipLastWords;

  /// [RecordSession.stopToPreview].
  const factory RecordIntent.stopToPreview() = RecordIntent$StopToPreview;

  /// [RecordSession.send].
  const factory RecordIntent.send() = RecordIntent$Send;

  /// [RecordSession.cancel].
  const factory RecordIntent.cancel() = RecordIntent$Cancel;

  /// [RecordSession.switchKind].
  const factory RecordIntent.switchKind(RecordKind kind) =
      RecordIntent$SwitchKind;

  /// The control shows [hint], if [RecordSkinPolicy.shows] lets it.
  const factory RecordIntent.showHint(RecordHint hint) = RecordIntent$ShowHint;

  /// The control offers the kinds to choose from.
  const factory RecordIntent.offerKinds() = RecordIntent$OfferKinds;

  /// The control asks whether to throw the recording away.
  const factory RecordIntent.askToDiscard() = RecordIntent$AskToDiscard;

  /// [RecordSession.playPreview] or [RecordSession.pausePreview], the one that
  /// changes something.
  const factory RecordIntent.togglePreview() = RecordIntent$TogglePreview;

  /// Whether the control does it, and not a session.
  bool get isForControl => switch (this) {
    RecordIntent$ShowHint() ||
    RecordIntent$OfferKinds() ||
    RecordIntent$AskToDiscard() => true,
    RecordIntent$Start() ||
    RecordIntent$Lock() ||
    RecordIntent$Resume() ||
    RecordIntent$StopToPreview() ||
    RecordIntent$Send() ||
    RecordIntent$Cancel() ||
    RecordIntent$SwitchKind() ||
    RecordIntent$Pause() ||
    RecordIntent$Dictate() ||
    RecordIntent$KeepText() ||
    RecordIntent$SendText() ||
    RecordIntent$SkipLastWords() ||
    RecordIntent$TogglePreview() => false,
  };

  /// Calls the intent on [session] for [ownerKey]. False, and nothing done,
  /// when it [isForControl].
  bool applyTo(RecordSession session, {required Object ownerKey}) {
    switch (this) {
      case RecordIntent$Start():
        session.start(ownerKey);
      case RecordIntent$Lock():
        session.lock();
      case RecordIntent$Resume():
        session.resume();
      case RecordIntent$StopToPreview():
        session.stopToPreview();
      case RecordIntent$Send():
        session.send();
      case RecordIntent$Cancel():
        session.cancel();
      case RecordIntent$SwitchKind(:final kind):
        session.switchKind(ownerKey, kind);
      case RecordIntent$Pause():
        session.pause();
      case RecordIntent$Dictate():
        session.dictate(ownerKey);
      case RecordIntent$KeepText():
        session.keepText();
      case RecordIntent$SendText():
        session.sendText();
      case RecordIntent$SkipLastWords():
        session.skipLastWords();
      case RecordIntent$TogglePreview():
        final isPlaying = switch (session.phase.value) {
          RecordPhase$Preview(:final playback?) => playback.isPlaying,
          _ => false,
        };
        isPlaying ? session.pausePreview() : session.playPreview();
      case RecordIntent$ShowHint() ||
          RecordIntent$OfferKinds() ||
          RecordIntent$AskToDiscard():
        return false;
    }
    return true;
  }
}

/// See [RecordIntent.start].
final class RecordIntent$Start extends RecordIntent {
  /// Creates the intent.
  const RecordIntent$Start();

  @override
  bool operator ==(Object other) => other is RecordIntent$Start;

  @override
  int get hashCode => (RecordIntent$Start).hashCode;

  @override
  String toString() => 'RecordIntent.start()';
}

/// See [RecordIntent.lock].
final class RecordIntent$Lock extends RecordIntent {
  /// Creates the intent.
  const RecordIntent$Lock();

  @override
  bool operator ==(Object other) => other is RecordIntent$Lock;

  @override
  int get hashCode => (RecordIntent$Lock).hashCode;

  @override
  String toString() => 'RecordIntent.lock()';
}

/// See [RecordIntent.resume].
final class RecordIntent$Resume extends RecordIntent {
  /// Creates the intent.
  const RecordIntent$Resume();

  @override
  bool operator ==(Object other) => other is RecordIntent$Resume;

  @override
  int get hashCode => (RecordIntent$Resume).hashCode;

  @override
  String toString() => 'RecordIntent.resume()';
}

/// See [RecordIntent.stopToPreview].
final class RecordIntent$StopToPreview extends RecordIntent {
  /// Creates the intent.
  const RecordIntent$StopToPreview();

  @override
  bool operator ==(Object other) => other is RecordIntent$StopToPreview;

  @override
  int get hashCode => (RecordIntent$StopToPreview).hashCode;

  @override
  String toString() => 'RecordIntent.stopToPreview()';
}

/// See [RecordIntent.send].
final class RecordIntent$Send extends RecordIntent {
  /// Creates the intent.
  const RecordIntent$Send();

  @override
  bool operator ==(Object other) => other is RecordIntent$Send;

  @override
  int get hashCode => (RecordIntent$Send).hashCode;

  @override
  String toString() => 'RecordIntent.send()';
}

/// See [RecordIntent.cancel].
final class RecordIntent$Cancel extends RecordIntent {
  /// Creates the intent.
  const RecordIntent$Cancel();

  @override
  bool operator ==(Object other) => other is RecordIntent$Cancel;

  @override
  int get hashCode => (RecordIntent$Cancel).hashCode;

  @override
  String toString() => 'RecordIntent.cancel()';
}

/// See [RecordIntent.switchKind].
final class RecordIntent$SwitchKind extends RecordIntent {
  /// Creates the intent.
  const RecordIntent$SwitchKind(this.kind);

  /// The kind the next recording is of.
  final RecordKind kind;

  @override
  bool operator ==(Object other) =>
      other is RecordIntent$SwitchKind && other.kind == kind;

  @override
  int get hashCode => Object.hash(RecordIntent$SwitchKind, kind);

  @override
  String toString() => 'RecordIntent.switchKind(${kind.name})';
}

/// See [RecordIntent.pause].
final class RecordIntent$Pause extends RecordIntent {
  /// Creates the intent.
  const RecordIntent$Pause();

  @override
  bool operator ==(Object other) => other is RecordIntent$Pause;

  @override
  int get hashCode => (RecordIntent$Pause).hashCode;

  @override
  String toString() => 'RecordIntent.pause()';
}

/// See [RecordIntent.dictate].
final class RecordIntent$Dictate extends RecordIntent {
  /// Creates the intent.
  const RecordIntent$Dictate();

  @override
  bool operator ==(Object other) => other is RecordIntent$Dictate;

  @override
  int get hashCode => (RecordIntent$Dictate).hashCode;

  @override
  String toString() => 'RecordIntent.dictate()';
}

/// See [RecordIntent.keepText].
final class RecordIntent$KeepText extends RecordIntent {
  /// Creates the intent.
  const RecordIntent$KeepText();

  @override
  bool operator ==(Object other) => other is RecordIntent$KeepText;

  @override
  int get hashCode => (RecordIntent$KeepText).hashCode;

  @override
  String toString() => 'RecordIntent.keepText()';
}

/// See [RecordIntent.sendText].
final class RecordIntent$SendText extends RecordIntent {
  /// Creates the intent.
  const RecordIntent$SendText();

  @override
  bool operator ==(Object other) => other is RecordIntent$SendText;

  @override
  int get hashCode => (RecordIntent$SendText).hashCode;

  @override
  String toString() => 'RecordIntent.sendText()';
}

/// See [RecordIntent.skipLastWords].
final class RecordIntent$SkipLastWords extends RecordIntent {
  /// Creates the intent.
  const RecordIntent$SkipLastWords();

  @override
  bool operator ==(Object other) => other is RecordIntent$SkipLastWords;

  @override
  int get hashCode => (RecordIntent$SkipLastWords).hashCode;

  @override
  String toString() => 'RecordIntent.skipLastWords()';
}

/// See [RecordIntent.showHint].
final class RecordIntent$ShowHint extends RecordIntent {
  /// Creates the intent.
  const RecordIntent$ShowHint(this.hint);

  /// The hint.
  final RecordHint hint;

  @override
  bool operator ==(Object other) =>
      other is RecordIntent$ShowHint && other.hint == hint;

  @override
  int get hashCode => Object.hash(RecordIntent$ShowHint, hint);

  @override
  String toString() => 'RecordIntent.showHint(${hint.name})';
}

/// See [RecordIntent.offerKinds].
final class RecordIntent$OfferKinds extends RecordIntent {
  /// Creates the intent.
  const RecordIntent$OfferKinds();

  @override
  bool operator ==(Object other) => other is RecordIntent$OfferKinds;

  @override
  int get hashCode => (RecordIntent$OfferKinds).hashCode;

  @override
  String toString() => 'RecordIntent.offerKinds()';
}

/// See [RecordIntent.askToDiscard].
final class RecordIntent$AskToDiscard extends RecordIntent {
  /// Creates the intent.
  const RecordIntent$AskToDiscard();

  @override
  bool operator ==(Object other) => other is RecordIntent$AskToDiscard;

  @override
  int get hashCode => (RecordIntent$AskToDiscard).hashCode;

  @override
  String toString() => 'RecordIntent.askToDiscard()';
}

/// See [RecordIntent.togglePreview].
final class RecordIntent$TogglePreview extends RecordIntent {
  /// Creates the intent.
  const RecordIntent$TogglePreview();

  @override
  bool operator ==(Object other) => other is RecordIntent$TogglePreview;

  @override
  int get hashCode => (RecordIntent$TogglePreview).hashCode;

  @override
  String toString() => 'RecordIntent.togglePreview()';
}

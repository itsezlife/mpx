import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// Where the cutout stands, for its controls and for the picture.
@immutable
final class CutoutState {
  /// Creates the state.
  const CutoutState({
    required this.size,
    this.part,
    this.offer = const CutoutOffer$None(),
    this.phase = const CutoutPhase$Idle(),
    this.brush,
    this.isSizing = false,
  });

  /// The part of the recipe, a stroke in progress included; null when nothing
  /// is cut.
  final CutoutPart? part;

  /// Whether there is something to cut out by itself.
  final CutoutOffer offer;

  /// What is going on.
  final CutoutPhase phase;

  /// What a finger on the picture does to the mask; null when nothing.
  final MaskMode? brush;

  /// Where the brush's size control stands, 0 to 1.
  final double size;

  /// Whether the user is choosing the size now: how large it is should show.
  final bool isSizing;

  /// Whether a subject was cut out.
  bool get isCut => part?.baseMask != null;

  /// Whether a subject can be picked now: the button that cuts out shows. Not
  /// once one is cut; then `CutoutController.removeCut` is there instead.
  bool get canPick =>
      offer is CutoutOffer$Ready && !isCut && phase is CutoutPhase$Idle;

  /// Whether nothing is under way that must end first.
  bool get isReady => switch (phase) {
    CutoutPhase$Idle() || CutoutPhase$Picking() => true,
    CutoutPhase$Cutting() ||
    CutoutPhase$Stroking() ||
    CutoutPhase$Outlining() => false,
  };

  @override
  bool operator ==(Object other) =>
      other is CutoutState &&
      other.part == part &&
      other.offer == offer &&
      other.phase == phase &&
      other.brush == brush &&
      other.size == size &&
      other.isSizing == isSizing;

  @override
  int get hashCode => Object.hash(part, offer, phase, brush, size, isSizing);

  @override
  String toString() =>
      'CutoutState($part, $offer, $phase, brush: ${brush?.name}, $size)';
}

/// Whether subjects were found to cut out. Whatever it says, the mask can be
/// worked by hand.
@immutable
sealed class CutoutOffer {
  const CutoutOffer();
}

/// Nothing: no segmenter, none on this device, no subject in the picture, or
/// a picture that is cut out already.
final class CutoutOffer$None extends CutoutOffer {
  /// Creates the offer.
  const CutoutOffer$None();

  @override
  bool operator ==(Object other) => other is CutoutOffer$None;

  @override
  int get hashCode => (CutoutOffer$None).hashCode;

  @override
  String toString() => 'none';
}

/// Not yet: the segmenter gets its model. It is asked again until it has it.
final class CutoutOffer$Preparing extends CutoutOffer {
  /// Creates the offer.
  const CutoutOffer$Preparing([this.progress]);

  /// How much of the model is there, 0 to 1; null when that is not known.
  final double? progress;

  @override
  bool operator ==(Object other) =>
      other is CutoutOffer$Preparing && other.progress == progress;

  @override
  int get hashCode => Object.hash(CutoutOffer$Preparing, progress);

  @override
  String toString() => 'preparing($progress)';
}

/// The picture is being looked at.
final class CutoutOffer$Looking extends CutoutOffer {
  /// Creates the offer.
  const CutoutOffer$Looking();

  @override
  bool operator ==(Object other) => other is CutoutOffer$Looking;

  @override
  int get hashCode => (CutoutOffer$Looking).hashCode;

  @override
  String toString() => 'looking';
}

/// There are subjects.
final class CutoutOffer$Ready extends CutoutOffer {
  /// Creates the offer.
  const CutoutOffer$Ready(this.count);

  /// How many.
  final int count;

  @override
  bool operator ==(Object other) =>
      other is CutoutOffer$Ready && other.count == count;

  @override
  int get hashCode => Object.hash(CutoutOffer$Ready, count);

  @override
  String toString() => 'ready($count)';
}

/// What is going on in the cutout.
@immutable
sealed class CutoutPhase {
  const CutoutPhase();
}

/// Nothing.
final class CutoutPhase$Idle extends CutoutPhase {
  /// Creates the phase.
  const CutoutPhase$Idle();

  @override
  bool operator ==(Object other) => other is CutoutPhase$Idle;

  @override
  int get hashCode => (CutoutPhase$Idle).hashCode;

  @override
  String toString() => 'idle';
}

/// Every subject has its contour, and a tap picks one.
final class CutoutPhase$Picking extends CutoutPhase {
  /// Creates the phase.
  const CutoutPhase$Picking();

  @override
  bool operator ==(Object other) => other is CutoutPhase$Picking;

  @override
  int get hashCode => (CutoutPhase$Picking).hashCode;

  @override
  String toString() => 'picking';
}

/// The picked one stays and the rest goes, while its mask is made.
final class CutoutPhase$Cutting extends CutoutPhase {
  /// Creates the phase.
  const CutoutPhase$Cutting();

  @override
  bool operator ==(Object other) => other is CutoutPhase$Cutting;

  @override
  int get hashCode => (CutoutPhase$Cutting).hashCode;

  @override
  String toString() => 'cutting';
}

/// A finger erases or restores.
final class CutoutPhase$Stroking extends CutoutPhase {
  /// Creates the phase.
  const CutoutPhase$Stroking();

  @override
  bool operator ==(Object other) => other is CutoutPhase$Stroking;

  @override
  int get hashCode => (CutoutPhase$Stroking).hashCode;

  @override
  String toString() => 'stroking';
}

/// The outline's slider is held.
final class CutoutPhase$Outlining extends CutoutPhase {
  /// Creates the phase.
  const CutoutPhase$Outlining();

  @override
  bool operator ==(Object other) => other is CutoutPhase$Outlining;

  @override
  int get hashCode => (CutoutPhase$Outlining).hashCode;

  @override
  String toString() => 'outlining';
}

/// Something that happened in the cutout.
@immutable
sealed class CutoutEvent {
  const CutoutEvent();
}

/// A cut, a stroke or a change of the outline is done: one step of a history.
final class CutoutEvent$Step extends CutoutEvent {
  /// Creates the event.
  const CutoutEvent$Step(this.part);

  /// The part after it.
  final CutoutPart? part;

  @override
  bool operator ==(Object other) =>
      other is CutoutEvent$Step && other.part == part;

  @override
  int get hashCode => Object.hash(CutoutEvent$Step, part);

  @override
  String toString() => 'CutoutEvent.step($part)';
}

/// A subject was tapped and is being cut out: a moment for a haptic.
final class CutoutEvent$Picked extends CutoutEvent {
  /// Creates the event.
  const CutoutEvent$Picked();

  @override
  bool operator ==(Object other) => other is CutoutEvent$Picked;

  @override
  int get hashCode => (CutoutEvent$Picked).hashCode;

  @override
  String toString() => 'CutoutEvent.picked';
}

/// The picked subject could not be cut out; it can be picked again.
final class CutoutEvent$Failed extends CutoutEvent {
  /// Creates the event.
  const CutoutEvent$Failed(this.error);

  /// Why.
  final Object error;

  @override
  bool operator ==(Object other) =>
      other is CutoutEvent$Failed && other.error == error;

  @override
  int get hashCode => Object.hash(CutoutEvent$Failed, error);

  @override
  String toString() => 'CutoutEvent.failed($error)';
}

/// A stroke was refused: the policy's most are there.
final class CutoutEvent$Full extends CutoutEvent {
  /// Creates the event.
  const CutoutEvent$Full();

  @override
  bool operator ==(Object other) => other is CutoutEvent$Full;

  @override
  int get hashCode => (CutoutEvent$Full).hashCode;

  @override
  String toString() => 'CutoutEvent.full';
}

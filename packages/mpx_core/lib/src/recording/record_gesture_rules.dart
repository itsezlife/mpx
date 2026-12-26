import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/recording/record_skin_policy.dart';

/// How pressing the record button works.
@immutable
sealed class RecordPressRules {
  const RecordPressRules({this.guard = Duration.zero});

  /// Hold to record, let go to send; slide to cancel or to lock. A short
  /// press is a tap: it switches the kind.
  const factory RecordPressRules.hold({
    required Duration hold,
    required RecordSlideRules slide,
    bool holdsOnlyToSwitch,
    Duration tapWithin,
    RecordHint tapHint,
    bool sendsOnPress,
    Duration guard,
  }) = RecordPressRules$Hold;

  /// Click to record, click again to send. A longer press offers the kinds.
  const factory RecordPressRules.click({Duration? menuAfter, Duration guard}) =
      RecordPressRules$Click;

  /// A press of an idle button this soon after the last one gives nothing.
  final Duration guard;
}

/// See [RecordPressRules.hold].
final class RecordPressRules$Hold extends RecordPressRules {
  /// Creates the rules.
  const RecordPressRules$Hold({
    required this.hold,
    required this.slide,
    this.holdsOnlyToSwitch = false,
    this.tapWithin = Duration.zero,
    this.tapHint = RecordHint.hold,
    this.sendsOnPress = true,
    super.guard,
  });

  /// How long the button is held before it records.
  final Duration hold;

  /// Whether [hold] is there only to tell a tap that switches the kind: with
  /// one kind it records at once.
  final bool holdsOnlyToSwitch;

  /// A release this soon after the press is a tap even when it records
  /// already. The recording is sent, for the session to find it too short.
  final Duration tapWithin;

  /// The hint of a tap that switched the kind. One that could not shows
  /// [RecordHint.hold].
  final RecordHint tapHint;

  /// What sliding does.
  final RecordSlideRules slide;

  /// Whether a press on a locked recording's button sends at once, or its
  /// click.
  final bool sendsOnPress;

  @override
  bool operator ==(Object other) =>
      other is RecordPressRules$Hold &&
      other.hold == hold &&
      other.holdsOnlyToSwitch == holdsOnlyToSwitch &&
      other.tapWithin == tapWithin &&
      other.tapHint == tapHint &&
      other.slide == slide &&
      other.sendsOnPress == sendsOnPress &&
      other.guard == guard;

  @override
  int get hashCode => Object.hash(
    hold,
    holdsOnlyToSwitch,
    tapWithin,
    tapHint,
    slide,
    sendsOnPress,
    guard,
  );
}

/// See [RecordPressRules.click].
final class RecordPressRules$Click extends RecordPressRules {
  /// Creates the rules.
  const RecordPressRules$Click({this.menuAfter, super.guard});

  /// How long the idle button is held before the control offers the kinds;
  /// null when it never does by a hold.
  final Duration? menuAfter;

  @override
  bool operator ==(Object other) =>
      other is RecordPressRules$Click &&
      other.menuAfter == menuAfter &&
      other.guard == guard;

  @override
  int get hashCode => Object.hash(menuAfter, guard);
}

/// What sliding a held recording does.
@immutable
sealed class RecordSlideRules {
  const RecordSlideRules();

  /// By the way slid: to the left cancels, up locks.
  const factory RecordSlideRules.byDistance({
    required double cancelAt,
    required double lockAt,
    double? cancelShare,
    double? lockFullAt,
    double lockUnder,
    double releaseCancels,
    double? releaseLocksAt,
    double? flick,
    double stolenLocksUnder,
    bool keepsLargerAxis,
    bool fromFirstMove,
    bool countsWhileWaiting,
    RecordDictationAim? dictates,
  }) = RecordSlideRules$ByDistance;

  /// By where the pointer is: letting go outside the control cancels, and
  /// the height of the control's lock locks.
  const factory RecordSlideRules.byPlace() = RecordSlideRules$ByPlace;
}

/// See [RecordSlideRules.byDistance].
///
/// A distance is reached at its value.
final class RecordSlideRules$ByDistance extends RecordSlideRules {
  /// Creates the rules.
  const RecordSlideRules$ByDistance({
    required this.cancelAt,
    required this.lockAt,
    this.cancelShare,
    double? lockFullAt,
    this.lockUnder = 1,
    this.releaseCancels = 1,
    this.releaseLocksAt,
    this.flick,
    this.stolenLocksUnder = 1,
    this.keepsLargerAxis = false,
    this.fromFirstMove = false,
    this.countsWhileWaiting = false,
    this.dictates,
  }) : lockFullAt = lockFullAt ?? lockAt;

  /// How far left cancels at once.
  final double cancelAt;

  /// The share of the row's width that [cancelAt] is held to; null for none.
  final double? cancelShare;

  /// How far up locks at once.
  final double lockAt;

  /// Where the progress toward the lock is full.
  final double lockFullAt;

  /// The most progress toward cancel with which sliding up still locks.
  final double lockUnder;

  /// The progress toward cancel from which letting go cancels.
  final double releaseCancels;

  /// How far up letting go locks; null when it never does.
  final double? releaseLocksAt;

  /// The speed a second from which letting go cancels to the left and locks
  /// upwards, however far it is; null when speed does not count.
  final double? flick;

  /// The most progress toward cancel with which a press the system took away
  /// locks the recording. Further, it cancels.
  final double stolenLocksUnder;

  /// Whether letting go counts only the longer of the two ways.
  final bool keepsLargerAxis;

  /// Whether the way is measured from the first move after the recording
  /// began, and not from the press.
  final bool fromFirstMove;

  /// Whether sliding counts before the hold is over: to the left gives the
  /// press up, up starts locked.
  final bool countsWhileWaiting;

  /// The slide that turns a held voice into a dictation, where one is offered;
  /// null when there is none.
  final RecordDictationAim? dictates;

  /// How far left cancels in a row [rowWidth] wide.
  double cancelWay(double rowWidth) => switch (cancelShare) {
    final share? => math.min(share * rowWidth, cancelAt),
    null => cancelAt,
  };

  @override
  bool operator ==(Object other) =>
      other is RecordSlideRules$ByDistance &&
      other.cancelAt == cancelAt &&
      other.cancelShare == cancelShare &&
      other.lockAt == lockAt &&
      other.lockFullAt == lockFullAt &&
      other.lockUnder == lockUnder &&
      other.releaseCancels == releaseCancels &&
      other.releaseLocksAt == releaseLocksAt &&
      other.flick == flick &&
      other.stolenLocksUnder == stolenLocksUnder &&
      other.keepsLargerAxis == keepsLargerAxis &&
      other.fromFirstMove == fromFirstMove &&
      other.countsWhileWaiting == countsWhileWaiting &&
      other.dictates == dictates;

  @override
  int get hashCode => Object.hash(
    cancelAt,
    cancelShare,
    lockAt,
    lockFullAt,
    lockUnder,
    releaseCancels,
    releaseLocksAt,
    flick,
    stolenLocksUnder,
    keepsLargerAxis,
    fromFirstMove,
    countsWhileWaiting,
    dictates,
  );
}

/// The slide up and to the left that turns a held voice into a dictation. The
/// way is measured from the press. While it is aimed at, the ways to cancel
/// and to lock stand still.
@immutable
final class RecordDictationAim {
  /// Creates an aim.
  const RecordDictationAim({
    required this.commitsAt,
    required this.within,
    required this.from,
    double? keepsWithin,
    double? keepsFrom,
  }) : keepsWithin = keepsWithin ?? within,
       keepsFrom = keepsFrom ?? from;

  /// How far along the diagonal it dictates at once.
  final double commitsAt;

  /// How many degrees off the diagonal still aim.
  final double within;

  /// How far a slide has to be before it aims.
  final double from;

  /// [within] once it aims.
  final double keepsWithin;

  /// [from] once it aims.
  final double keepsFrom;

  @override
  bool operator ==(Object other) =>
      other is RecordDictationAim &&
      other.commitsAt == commitsAt &&
      other.within == within &&
      other.from == from &&
      other.keepsWithin == keepsWithin &&
      other.keepsFrom == keepsFrom;

  @override
  int get hashCode =>
      Object.hash(commitsAt, within, from, keepsWithin, keepsFrom);
}

/// See [RecordSlideRules.byPlace].
final class RecordSlideRules$ByPlace extends RecordSlideRules {
  /// Creates the rules.
  const RecordSlideRules$ByPlace();

  @override
  bool operator ==(Object other) => other is RecordSlideRules$ByPlace;

  @override
  int get hashCode => (RecordSlideRules$ByPlace).hashCode;
}

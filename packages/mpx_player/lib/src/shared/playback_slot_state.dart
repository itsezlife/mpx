import 'package:flutter/foundation.dart';
import 'package:mpx_player/src/player/player_state.dart';
import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/playback_queue.dart';

/// Why an item did not start, or cannot play.
enum PlaybackProblem {
  /// A call is on.
  callInProgress,

  /// The microphone records.
  microphoneTaken,

  /// The platform did not let it sound.
  activationFailed,

  /// Nothing here plays it.
  unplayable,

  /// Its bytes are not here and could not be fetched.
  missing,
}

/// A start that did not happen. Two are never equal, so each is told anew.
final class PlaybackRefusal {
  /// Says that [item] did not start because of [problem].
  const PlaybackRefusal(this.item, this.problem);

  /// What was to play.
  final PlaybackItem item;

  /// Why it does not.
  final PlaybackProblem problem;

  @override
  String toString() => 'PlaybackRefusal($item, ${problem.name})';
}

/// What a slot of a shared player does now.
///
/// | State | Means |
/// | --- | --- |
/// | [PlaybackSlotState$Empty] | it has no item |
/// | [PlaybackSlotState$Loading] | its item is to play and cannot yet: it waits for bytes, for the sound or for its engine |
/// | [PlaybackSlotState$Playing] | its item sounds |
/// | [PlaybackSlotState$Paused] | its item stands |
/// | [PlaybackSlotState$Failed] | its item cannot play |
///
/// All but the first are a [PlaybackSlotState$Holding].
@immutable
sealed class PlaybackSlotState {
  const PlaybackSlotState({
    this.speed = 1,
    this.repeat = PlaybackRepeat.off,
    this.order = PlaybackOrder.normal,
  });

  /// How fast the slot plays, 1 being as recorded; a scan does not show.
  final double speed;

  /// What the slot repeats.
  final PlaybackRepeat repeat;

  /// The order the slot goes through its queue in.
  final PlaybackOrder order;

  /// The slot's item, or null.
  PlaybackItem? get item => null;

  /// Whether the slot's item plays or is about to: what a button shows as
  /// "pause".
  bool get isOn => switch (this) {
    PlaybackSlotState$Loading() || PlaybackSlotState$Playing() => true,
    _ => false,
  };

  List<Object?> get _parts => [speed, repeat, order];

  @override
  bool operator ==(Object other) =>
      other is PlaybackSlotState &&
      other.runtimeType == runtimeType &&
      listEquals(other._parts, _parts);

  @override
  int get hashCode => Object.hash(runtimeType, Object.hashAll(_parts));

  String get _name => switch (this) {
    PlaybackSlotState$Empty() => 'empty',
    PlaybackSlotState$Loading() => 'loading',
    PlaybackSlotState$Playing() => 'playing',
    PlaybackSlotState$Paused() => 'paused',
    PlaybackSlotState$Failed() => 'failed',
  };

  @override
  String toString() => 'PlaybackSlotState.$_name(${_parts.join(', ')})';
}

/// The slot has no item.
final class PlaybackSlotState$Empty extends PlaybackSlotState {
  /// Creates the state.
  const PlaybackSlotState$Empty({super.speed, super.repeat, super.order});
}

/// The slot has an [item].
sealed class PlaybackSlotState$Holding extends PlaybackSlotState {
  const PlaybackSlotState$Holding(
    this.item, {
    super.speed,
    super.repeat,
    super.order,
    this.position = Duration.zero,
    this.duration,
    this.buffered = const [],
    this.hasNext = false,
    this.hasPrevious = false,
  });

  @override
  final PlaybackItem item;

  /// Where the item was as the state came. It is told again after a seek, not
  /// as time goes; a view reads `PlaybackSlot.position` while it paints.
  final Duration position;

  /// How long the item is, or null while nobody knows.
  final Duration? duration;

  /// What plays without waiting.
  final List<PlayerTimeRange> buffered;

  /// Whether the slot can go on to another item.
  final bool hasNext;

  /// Whether the slot can go back.
  final bool hasPrevious;

  @override
  List<Object?> get _parts => [
    ...super._parts,
    item,
    position,
    duration,
    buffered.length,
    ...buffered,
    hasNext,
    hasPrevious,
  ];
}

/// The item is to play and does not sound yet.
final class PlaybackSlotState$Loading extends PlaybackSlotState$Holding {
  /// Creates the state.
  const PlaybackSlotState$Loading(
    super.item, {
    super.speed,
    super.repeat,
    super.order,
    super.position,
    super.duration,
    super.buffered,
    super.hasNext,
    super.hasPrevious,
  });
}

/// The item sounds.
final class PlaybackSlotState$Playing extends PlaybackSlotState$Holding {
  /// Creates the state.
  const PlaybackSlotState$Playing(
    super.item, {
    super.speed,
    super.repeat,
    super.order,
    super.position,
    super.duration,
    super.buffered,
    super.hasNext,
    super.hasPrevious,
  });
}

/// The item stands.
final class PlaybackSlotState$Paused extends PlaybackSlotState$Holding {
  /// Creates the state.
  const PlaybackSlotState$Paused(
    super.item, {
    super.speed,
    super.repeat,
    super.order,
    super.position,
    super.duration,
    super.buffered,
    super.hasNext,
    super.hasPrevious,
    this.comesBack = false,
  });

  /// Whether it plays again by itself once what took the sound is over.
  final bool comesBack;

  @override
  List<Object?> get _parts => [...super._parts, comesBack];
}

/// The item cannot play. Playing it again is a new try.
final class PlaybackSlotState$Failed extends PlaybackSlotState$Holding {
  /// Creates the state.
  const PlaybackSlotState$Failed(
    super.item,
    this.problem, {
    this.error,
    super.speed,
    super.repeat,
    super.order,
    super.position,
    super.duration,
    super.hasNext,
    super.hasPrevious,
  });

  /// Why.
  final PlaybackProblem problem;

  /// What the player said, for a log.
  final Object? error;

  @override
  List<Object?> get _parts => [...super._parts, problem, error];
}

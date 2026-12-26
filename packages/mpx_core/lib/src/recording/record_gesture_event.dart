import 'package:flutter/foundation.dart';

/// What the user points with now.
enum RecordInputClass {
  /// A finger or a pen.
  touch,

  /// A mouse or a trackpad.
  mouse,
}

/// How wide the window is now, as the host divides widths.
enum RecordWidthClass {
  /// A phone's width.
  narrow,

  /// Wider than a phone.
  wide,
}

/// A button of a record control beside the record button.
enum RecordButton {
  /// Throws the recording or the take away.
  cancel,

  /// Stops a recording into its preview; there it records on.
  pause,
}

/// What a key means to a record control. Which key it is, is the host's.
enum RecordKey {
  /// Records a voice.
  recordVoice,

  /// Records a round video.
  recordRound,

  /// Sends what is written or recorded.
  submit,

  /// Plays or pauses the preview.
  togglePreview,

  /// Leaves what is open.
  dismiss,
}

/// A raw event of a record control, as a gesture policy takes it.
///
/// Every event says when it happened ([at]), on any clock that only goes
/// forward. Lengths are logical pixels: `dx` and `dy` lead from where the
/// press began, to the right and down. A control laid out from right to left
/// that cancels to the right turns the sign of `dx` and `vx` itself.
@immutable
sealed class RecordGestureEvent {
  const RecordGestureEvent(this.at);

  /// The record button is pressed. [isSecondary] for a mouse's second
  /// button.
  const factory RecordGestureEvent.down({
    required Duration at,
    RecordInputClass input,
    bool isSecondary,
  }) = RecordGestureEvent$Down;

  /// The press is [dx], [dy] from where it began. [isInside] says whether it
  /// is over the control: the record button, or the bar that stands for it
  /// while it records.
  const factory RecordGestureEvent.moved({
    required Duration at,
    required double dx,
    required double dy,
    bool isInside,
  }) = RecordGestureEvent$Moved;

  /// The press ends [dx], [dy] from where it began, moving [vx], [vy] a
  /// second.
  const factory RecordGestureEvent.up({
    required Duration at,
    double dx,
    double dy,
    double vx,
    double vy,
    bool isInside,
  }) = RecordGestureEvent$Up;

  /// The system took the press away.
  const factory RecordGestureEvent.cancelled({required Duration at}) =
      RecordGestureEvent$Cancelled;

  /// Time passed. A control sends it at `RecordGestureState.wakesAt`.
  const factory RecordGestureEvent.time({required Duration at}) =
      RecordGestureEvent$Time;

  /// Another button of the control was tapped.
  const factory RecordGestureEvent.tapped(
    RecordButton button, {
    required Duration at,
  }) = RecordGestureEvent$Tapped;

  /// A key went down. [isRepeat] for one that repeats while it is held.
  const factory RecordGestureEvent.key(
    RecordKey key, {
    required Duration at,
    bool isRepeat,
  }) = RecordGestureEvent$Key;

  /// When it happened.
  final Duration at;
}

/// See [RecordGestureEvent.down].
final class RecordGestureEvent$Down extends RecordGestureEvent {
  /// Creates the event.
  const RecordGestureEvent$Down({
    required Duration at,
    this.input = RecordInputClass.touch,
    this.isSecondary = false,
  }) : super(at);

  /// What pressed.
  final RecordInputClass input;

  /// Whether it was a mouse's second button.
  final bool isSecondary;
}

/// See [RecordGestureEvent.moved].
final class RecordGestureEvent$Moved extends RecordGestureEvent {
  /// Creates the event.
  const RecordGestureEvent$Moved({
    required Duration at,
    required this.dx,
    required this.dy,
    this.isInside = true,
  }) : super(at);

  /// How far to the right.
  final double dx;

  /// How far down.
  final double dy;

  /// Whether it is over the control.
  final bool isInside;
}

/// See [RecordGestureEvent.up].
final class RecordGestureEvent$Up extends RecordGestureEvent {
  /// Creates the event.
  const RecordGestureEvent$Up({
    required Duration at,
    this.dx = 0,
    this.dy = 0,
    this.vx = 0,
    this.vy = 0,
    this.isInside = true,
  }) : super(at);

  /// How far to the right.
  final double dx;

  /// How far down.
  final double dy;

  /// How fast to the right, a second.
  final double vx;

  /// How fast down, a second.
  final double vy;

  /// Whether it is over the control.
  final bool isInside;
}

/// See [RecordGestureEvent.cancelled].
final class RecordGestureEvent$Cancelled extends RecordGestureEvent {
  /// Creates the event.
  const RecordGestureEvent$Cancelled({required Duration at}) : super(at);
}

/// See [RecordGestureEvent.time].
final class RecordGestureEvent$Time extends RecordGestureEvent {
  /// Creates the event.
  const RecordGestureEvent$Time({required Duration at}) : super(at);
}

/// See [RecordGestureEvent.tapped].
final class RecordGestureEvent$Tapped extends RecordGestureEvent {
  /// Creates the event.
  const RecordGestureEvent$Tapped(this.button, {required Duration at})
    : super(at);

  /// The button.
  final RecordButton button;
}

/// See [RecordGestureEvent.key].
final class RecordGestureEvent$Key extends RecordGestureEvent {
  /// Creates the event.
  const RecordGestureEvent$Key(
    this.key, {
    required Duration at,
    this.isRepeat = false,
  }) : super(at);

  /// What the key means.
  final RecordKey key;

  /// Whether the key was already down.
  final bool isRepeat;
}

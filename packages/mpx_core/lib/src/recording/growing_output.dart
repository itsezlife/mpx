import 'package:flutter/foundation.dart';

/// A file that can be read while it is still being written.
///
/// The bytes up to what [state] says do not change any more: a reader may
/// take them at once. It ends once, finished or discarded.
abstract interface class GrowingOutput {
  /// The file.
  String get path;

  /// How far it is written.
  ValueListenable<GrowingOutputState> get state;
}

/// How far a [GrowingOutput] is.
@immutable
sealed class GrowingOutputState {
  const GrowingOutputState();

  /// Written up to byte [written], and still growing.
  const factory GrowingOutputState.growing(int written) =
      GrowingOutputState$Growing;

  /// Whole: [length] bytes.
  const factory GrowingOutputState.finished(int length) =
      GrowingOutputState$Finished;

  /// Not wanted: the recording was cancelled or cut. What a reader took is
  /// dropped.
  const factory GrowingOutputState.discarded() = GrowingOutputState$Discarded;
}

/// See [GrowingOutputState.growing].
final class GrowingOutputState$Growing extends GrowingOutputState {
  /// Creates the state.
  const GrowingOutputState$Growing(this.written);

  /// The bytes that stand.
  final int written;

  @override
  bool operator ==(Object other) =>
      other is GrowingOutputState$Growing && other.written == written;

  @override
  int get hashCode => Object.hash(GrowingOutputState$Growing, written);

  @override
  String toString() => 'GrowingOutputState.growing($written)';
}

/// See [GrowingOutputState.finished].
final class GrowingOutputState$Finished extends GrowingOutputState {
  /// Creates the state.
  const GrowingOutputState$Finished(this.length);

  /// The size of the file in bytes.
  final int length;

  @override
  bool operator ==(Object other) =>
      other is GrowingOutputState$Finished && other.length == length;

  @override
  int get hashCode => Object.hash(GrowingOutputState$Finished, length);

  @override
  String toString() => 'GrowingOutputState.finished($length)';
}

/// See [GrowingOutputState.discarded].
final class GrowingOutputState$Discarded extends GrowingOutputState {
  /// Creates the state.
  const GrowingOutputState$Discarded();

  @override
  bool operator ==(Object other) => other is GrowingOutputState$Discarded;

  @override
  int get hashCode => (GrowingOutputState$Discarded).hashCode;

  @override
  String toString() => 'GrowingOutputState.discarded()';
}

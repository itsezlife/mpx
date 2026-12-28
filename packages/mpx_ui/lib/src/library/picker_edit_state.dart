import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

/// What a picker's editor is at. One thing at a time: anything but
/// [PickerEditState$Idle] refuses the next.
@immutable
sealed class PickerEditState {
  const PickerEditState();

  /// The item being edited, by the key the selection holds; null when idle.
  MediaKey? get key;
}

/// Nothing is being edited.
final class PickerEditState$Idle extends PickerEditState {
  /// Creates the state.
  const PickerEditState$Idle();

  @override
  MediaKey? get key => null;

  @override
  bool operator ==(Object other) => other is PickerEditState$Idle;

  @override
  int get hashCode => (PickerEditState$Idle).hashCode;

  @override
  String toString() => 'idle';
}

/// A tool was asked for: the page is held and the original opens behind it.
final class PickerEditState$Opening extends PickerEditState {
  /// Creates the state.
  const PickerEditState$Opening(this.key, this.tool);

  @override
  final MediaKey key;

  /// The tool on its way.
  final EditTool tool;

  @override
  bool operator ==(Object other) =>
      other is PickerEditState$Opening &&
      other.key == key &&
      other.tool == tool;

  @override
  int get hashCode => Object.hash(PickerEditState$Opening, key, tool);

  @override
  String toString() => 'opening(${tool.name})';
}

/// The edit surface lies over the page, until the page shows what came of it.
final class PickerEditState$Open extends PickerEditState {
  /// Creates the state.
  const PickerEditState$Open(this.key, this.surface, {this.endsItself = true});

  @override
  final MediaKey key;

  /// The surface.
  final EditSurfaceController surface;

  /// Whether the edit ends by itself when its tool is left. No longer once
  /// finishing failed or was taken back: the surface then shows its own row of
  /// tools, to try again or to drop the change.
  final bool endsItself;

  @override
  bool operator ==(Object other) =>
      other is PickerEditState$Open &&
      other.key == key &&
      identical(other.surface, surface) &&
      other.endsItself == endsItself;

  @override
  int get hashCode =>
      Object.hash(PickerEditState$Open, key, surface, endsItself);

  @override
  String toString() => 'open($surface, endsItself: $endsItself)';
}

/// Something else is made of the item: its file in another quality, or an edit
/// in a route of its own.
final class PickerEditState$Busy extends PickerEditState {
  /// Creates the state.
  const PickerEditState$Busy(this.key, {this.photoHd});

  @override
  final MediaKey key;

  /// The quality on its way; null when it is not about that.
  final bool? photoHd;

  @override
  bool operator ==(Object other) =>
      other is PickerEditState$Busy &&
      other.key == key &&
      other.photoHd == photoHd;

  @override
  int get hashCode => Object.hash(PickerEditState$Busy, key, photoHd);

  @override
  String toString() => 'busy(photoHd: $photoHd)';
}

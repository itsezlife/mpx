import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:mpx_editor/src/skin/editor_glyph.dart';

/// One line of an `EditorMenu`.
@immutable
sealed class EditorMenuEntry {
  const EditorMenuEntry({required this.label, this.glyph});

  /// What it says.
  final String label;

  /// Its sign, in a column.
  final EditorGlyph? glyph;
}

/// Does something.
final class EditorMenuEntry$Item extends EditorMenuEntry {
  /// Creates the entry.
  const EditorMenuEntry$Item({
    required super.label,
    required this.onChosen,
    super.glyph,
    this.isChecked,
    this.keepsOpen = false,
    this.onHeld,
    this.style,
  });

  /// Called once, after the menu was told to close.
  final VoidCallback onChosen;

  /// Whether it is on; null for one that only acts.
  final bool? isChecked;

  /// Whether the menu stays, for something that is turned on and off.
  final bool keepsOpen;

  /// Called for a finger that rests on it; the menu stays.
  final VoidCallback? onHeld;

  /// Changes the type of [label]: a typeface in its own letters.
  final TextStyle? style;
}

/// Shows [entries] in place of the menu's own, with a way back.
final class EditorMenuEntry$Group extends EditorMenuEntry {
  /// Creates the entry.
  const EditorMenuEntry$Group({
    required super.label,
    required this.entries,
    super.glyph,
  });

  /// What is in it.
  final List<EditorMenuEntry> entries;
}

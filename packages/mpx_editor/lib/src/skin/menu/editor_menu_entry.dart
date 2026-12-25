import 'package:flutter/widgets.dart';
import 'package:mpx_editor/src/skin/editor_glyph.dart';

/// One line of an `EditorMenu`.
@immutable
sealed class EditorMenuEntry {
  const EditorMenuEntry();

  /// Does something.
  const factory EditorMenuEntry.item({
    required String label,
    required VoidCallback onChosen,
    EditorGlyph? glyph,
    String? shortcut,
    bool? isChecked,
    bool keepsOpen,
    VoidCallback? onHeld,
    TextStyle? style,
    String? semantics,
  }) = EditorMenuEntry$Item;

  /// Shows [entries] in place of the menu's own, with a way back, or in a menu
  /// beside it (`EditorMenuPolicy.opensBeside`).
  const factory EditorMenuEntry.group({
    required String label,
    required List<EditorMenuEntry> entries,
    EditorGlyph? glyph,
  }) = EditorMenuEntry$Group;

  /// A line between what is above and below; nothing in a row of words.
  const factory EditorMenuEntry.separator() = EditorMenuEntry$Separator;

  /// Says something about the entries, and is not chosen.
  const factory EditorMenuEntry.text(String text) = EditorMenuEntry$Text;

  /// A line of the host's own; `close` puts the menu away.
  const factory EditorMenuEntry.custom(
    Widget Function(BuildContext context, VoidCallback close) builder,
  ) = EditorMenuEntry$Custom;
}

/// See [EditorMenuEntry.item].
final class EditorMenuEntry$Item extends EditorMenuEntry {
  /// Creates the entry.
  const EditorMenuEntry$Item({
    required this.label,
    required this.onChosen,
    this.glyph,
    this.shortcut,
    this.isChecked,
    this.keepsOpen = false,
    this.onHeld,
    this.style,
    this.semantics,
  });

  /// What it says.
  final String label;

  /// Its sign, in a column.
  final EditorGlyph? glyph;

  /// The keys that do the same, in a column: `EditShortcut.nameIn`.
  final String? shortcut;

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

  /// What screen readers say in place of [label].
  final String? semantics;
}

/// See [EditorMenuEntry.group].
final class EditorMenuEntry$Group extends EditorMenuEntry {
  /// Creates the entry.
  const EditorMenuEntry$Group({
    required this.label,
    required this.entries,
    this.glyph,
  });

  /// What it says.
  final String label;

  /// Its sign, in a column.
  final EditorGlyph? glyph;

  /// What is in it.
  final List<EditorMenuEntry> entries;
}

/// See [EditorMenuEntry.separator].
final class EditorMenuEntry$Separator extends EditorMenuEntry {
  /// Creates the entry.
  const EditorMenuEntry$Separator();
}

/// See [EditorMenuEntry.text].
final class EditorMenuEntry$Text extends EditorMenuEntry {
  /// Creates the entry.
  const EditorMenuEntry$Text(this.text);

  /// What it says.
  final String text;
}

/// See [EditorMenuEntry.custom].
final class EditorMenuEntry$Custom extends EditorMenuEntry {
  /// Creates the entry.
  const EditorMenuEntry$Custom(this.builder);

  /// Builds it; `close` puts the menu away.
  final Widget Function(BuildContext context, VoidCallback close) builder;
}

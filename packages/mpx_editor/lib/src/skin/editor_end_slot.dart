import 'package:flutter/widgets.dart';
import 'package:mpx_editor/src/shell/shell.dart';

/// A button of the host's beside the one that finishes the edit: another way
/// to finish it, such as a copy next to the one that is edited.
///
/// It is there where the surface rests, not in a tool. On a phone and in the
/// column it is the outermost of the row, at the height of the button that
/// finishes; on the bar of a window it is one more sign before the word that
/// does. Its look follows the form (`EditorLook.formOf`):
///
/// ```dart
/// EditorSkin(
///   look,
///   EditorEndSlot(
///     (context, surface) => EditorWindowGlyph(
///       glyph: look.glyphs.done,
///       label: 'Save a copy',
///       look: look,
///       onPressed: surface.done,
///     ),
///   ),
/// );
/// ```
@immutable
final class EditorEndSlot {
  /// Creates the place for what [builder] makes.
  const EditorEndSlot(this.builder);

  /// Builds the button; null while there is none, which takes no room. It is
  /// asked on every build of the row.
  final Widget? Function(BuildContext context, EditSurfaceController surface)
  builder;
}

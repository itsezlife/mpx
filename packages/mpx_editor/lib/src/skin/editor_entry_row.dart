import 'package:flutter/widgets.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_bars.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';

/// The row of tools on a host's page, where no edit is open yet: as an
/// [EditorToolRow] looks, without its ends.
class EditorEntryRow extends StatelessWidget {
  /// Shows [row].
  const EditorEntryRow({required this.row, required this.look, super.key});

  /// What there is.
  final EditEntryRow row;

  /// The look.
  final EditorLook look;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens, :labels, :glyphs) = look;
    final EditEntryRow(:onEnter, :photoHd, :onPhotoHd) = row;
    return EditorRowShade(
      tokens: tokens,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: EditorToolPlate(
          tokens: tokens,
          items: [
            for (final tool in row.tools)
              EditorGlyphButton(
                glyph: glyphs.of(tool),
                label: labels.nameOf(tool),
                tokens: tokens,
                isAccented: row.edited.contains(EditMode.of(tool)),
                width: double.infinity,
                onPressed: onEnter == null ? null : () => onEnter(tool),
              ),
            if (photoHd != null)
              EditorPhotoQuality(
                photoHd: photoHd,
                look: look,
                onPressed: onPhotoHd == null ? null : () => onPhotoHd(!photoHd),
              ),
          ],
        ),
      ),
    );
  }
}

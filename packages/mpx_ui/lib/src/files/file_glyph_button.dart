import 'package:flutter/widgets.dart';
import 'package:mpx_ui/src/files/file_browser_glyph.dart';
import 'package:mpx_ui/src/files/file_browser_skin.dart';
import 'package:mpx_ui/src/files/file_press.dart';

/// A button of a file browser's header or search field: a glyph in a box,
/// with round ends.
class FileGlyphButton extends StatelessWidget {
  /// Creates the button.
  const FileGlyphButton({
    required this.glyph,
    required this.label,
    required this.size,
    required this.glyphExtent,
    required this.skin,
    required this.onTap,
    this.color,
    super.key,
  });

  /// The picture.
  final FileBrowserGlyph glyph;

  /// The words for a screen reader.
  final String label;

  /// The target.
  final Size size;

  /// The picture's side.
  final double glyphExtent;

  /// Colours, glyphs and press feedback.
  final FileBrowserSkin skin;

  /// The picture's colour, or null for the tokens' icon.
  final Color? color;

  /// What a tap does.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: label,
    onTap: onTap,
    child: ExcludeSemantics(
      child: (skin.press ?? FilePress.highlight)(
        context,
        FilePress(
          onTap: onTap,
          color: skin.tokens.row.pressed,
          radius: BorderRadius.circular(size.shortestSide / 2),
          child: SizedBox.fromSize(
            size: size,
            child: Center(
              child: IconTheme(
                data: IconThemeData(
                  size: glyphExtent,
                  color: color ?? skin.tokens.icon,
                ),
                child: Builder(
                  builder: (context) => skin.glyph(context, glyph),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

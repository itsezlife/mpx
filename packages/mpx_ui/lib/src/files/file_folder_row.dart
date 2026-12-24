import 'package:flutter/widgets.dart';
import 'package:mpx_ui/src/files/file_browser_skin.dart';
import 'package:mpx_ui/src/files/file_browser_style.dart';
import 'package:mpx_ui/src/files/file_press.dart';
import 'package:mpx_ui/src/text/mpx_text_root.dart';

/// A root, a folder or a host's action as a row: a glyph, on a disc where
/// the style has one, a title and a line under it.
class FileFolderRow extends StatelessWidget {
  /// Creates the row.
  const FileFolderRow({
    required this.text,
    required this.glyph,
    required this.disc,
    required this.style,
    required this.skin,
    required this.onTap,
    super.key,
  });

  /// The title, and the line under it.
  final FileBrowserText text;

  /// The picture, drawn in the ambient [IconTheme].
  final Widget glyph;

  /// The disc's colour.
  final Color disc;

  /// The measures.
  final FileFolderRowStyle style;

  /// Colours and press feedback.
  final FileBrowserSkin skin;

  /// What a tap does.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final FileBrowserSkin(:tokens, :press) = skin;
    final subtitle = style.showsSubtitle ? text.subtitle : null;
    return Semantics(
      container: true,
      button: true,
      label: [text.title, ?subtitle].join(', '),
      onTap: onTap,
      child: ExcludeSemantics(
        child: MpxTextRoot.wrap(
          context,
          Builder(
            builder: (context) => (press ?? FilePress.highlight)(
              context,
              FilePress(
                onTap: onTap,
                color: tokens.row.pressed,
                child: _content(tokens, subtitle),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(FileBrowserTokens tokens, String? subtitle) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: style.height),
    child: Row(
      children: [
        SizedBox(
          width: style.textStart,
          child: Padding(
            padding: EdgeInsetsDirectional.only(start: style.glyphStart),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: SizedBox.square(
                dimension: style.discExtent,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: style.onDisc ? disc : null,
                  ),
                  child: Center(
                    child: IconTheme(
                      data: IconThemeData(
                        size: style.glyphExtent,
                        color: style.onDisc
                            ? tokens.discForeground
                            : tokens.accent,
                      ),
                      child: glyph,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                text.title,
                style: style.titleStyle.copyWith(
                  color: style.onDisc ? tokens.row.name : tokens.accent,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (subtitle != null) ...[
                SizedBox(height: style.textGap),
                Text(
                  subtitle,
                  style: style.subtitleStyle.copyWith(
                    color: tokens.row.subtitle,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                SizedBox(height: style.textLift),
              ],
            ],
          ),
        ),
        SizedBox(width: style.endInset),
      ],
    ),
  );
}

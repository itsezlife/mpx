import 'package:flutter/widgets.dart';
import 'package:mpx_ui/src/files/file_browser_notice.dart';
import 'package:mpx_ui/src/files/file_browser_skin.dart';
import 'package:mpx_ui/src/files/file_browser_style.dart';
import 'package:mpx_ui/src/files/file_press.dart';
import 'package:mpx_ui/src/text/mpx_text_root.dart';

/// The stock form of a [FileBrowserNotice]: a picture, a title, a text, and a
/// button where there is something to do.
class FileNotice extends StatelessWidget {
  /// Creates the notice.
  const FileNotice({
    required this.notice,
    required this.skin,
    this.action,
    super.key,
  });

  /// The state.
  final FileBrowserNotice notice;

  /// Words, measures, colours, pictures and press feedback.
  final FileBrowserSkin skin;

  /// The button's label and what it does.
  final (String, VoidCallback)? action;

  static const double _buttonHeight = 44;

  @override
  Widget build(BuildContext context) {
    final FileBrowserSkin(:tokens, :labels) = skin;
    final style = skin.style.notice;
    final text = labels.noticeOf(notice);
    return MpxTextRoot.wrap(
      context,
      Padding(
        padding: EdgeInsets.symmetric(
          horizontal: style.inset,
          vertical: style.titleGap,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Smaller where the space left over is short.
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: style.glyphExtent,
                  maxHeight: style.glyphExtent,
                ),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: FittedBox(
                    child: ExcludeSemantics(
                      child: SizedBox.square(
                        dimension: style.glyphExtent,
                        child:
                            skin.noticePicture?.call(context, notice) ??
                            _glyph(style),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(height: style.titleGap),
            Text(
              text.title,
              style: style.titleStyle.copyWith(color: tokens.noticeTitle),
              textAlign: TextAlign.center,
            ),
            if (text.subtitle case final subtitle?) ...[
              SizedBox(height: style.textGap),
              Text(
                subtitle,
                style: style.textStyle.copyWith(color: tokens.noticeText),
                textAlign: TextAlign.center,
              ),
            ],
            if (action case (final label, final onTap)) ...[
              SizedBox(height: style.titleGap),
              _button(style, label, onTap),
            ],
          ],
        ),
      ),
    );
  }

  Widget _glyph(FileNoticeStyle style) => IconTheme(
    data: IconThemeData(
      // The picture's room, not the strokes' own.
      size: style.glyphExtent / 2,
      color: skin.tokens.noticeGlyph,
    ),
    child: Padding(
      padding: EdgeInsets.all(style.glyphExtent / 4),
      child: Builder(builder: (context) => skin.glyph(context, notice.glyph)),
    ),
  );

  Widget _button(FileNoticeStyle style, String label, VoidCallback onTap) =>
      Semantics(
        container: true,
        button: true,
        label: label,
        onTap: onTap,
        child: ExcludeSemantics(
          child: Builder(
            builder: (context) => (skin.press ?? FilePress.highlight)(
              context,
              FilePress(
                onTap: onTap,
                color: skin.tokens.row.pressed,
                radius: BorderRadius.circular(_buttonHeight / 2),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: _buttonHeight),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: Text(
                        label,
                        style: style.textStyle.copyWith(
                          color: skin.tokens.accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

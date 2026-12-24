import 'package:flutter/material.dart';
import 'package:mpx_ui/src/files/file_browser_controller.dart';
import 'package:mpx_ui/src/files/file_browser_glyph.dart';
import 'package:mpx_ui/src/files/file_browser_skin.dart';
import 'package:mpx_ui/src/files/file_browser_style.dart';
import 'package:mpx_ui/src/files/file_glyph_button.dart';
import 'package:mpx_ui/src/text/mpx_text_root.dart';

/// The search field of a file browser, over [FileBrowserController.query].
///
/// Where the policy puts the search at the bottom, a host stands this field
/// over the keyboard and leaves it there: it comes up when the search opens
/// and goes down when it closes, and takes no room in between. It has its
/// own close button. A list under it keeps
/// [FileSearchFieldStyle.outerHeight] free. Where the policy puts the search
/// in the header, `FileBrowserHeader` shows it by itself.
///
/// It takes the keyboard as it comes. It needs an `Overlay` and Material's
/// localizations above it, as any Material text field does.
class FileBrowserSearchField extends StatefulWidget {
  /// Creates the field of [controller].
  const FileBrowserSearchField({
    required this.controller,
    required this.skin,
    super.key,
  });

  /// The browser.
  final FileBrowserController controller;

  /// Colours, words, glyphs and press feedback.
  final FileBrowserSkin skin;

  @override
  State<FileBrowserSearchField> createState() => _FileBrowserSearchFieldState();
}

class _FileBrowserSearchFieldState extends State<FileBrowserSearchField>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shown = AnimationController(
    vsync: this,
    duration: widget.controller.policy.searchField.enterDuration,
    value: _isOpen ? 1 : 0,
  );

  bool get _isOpen => widget.controller.search.value.isOpen;

  @override
  void initState() {
    super.initState();
    widget.controller.search.addListener(_onSearch);
  }

  @override
  void didUpdateWidget(FileBrowserSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    oldWidget.controller.search.removeListener(_onSearch);
    widget.controller.search.addListener(_onSearch);
    _shown.value = _isOpen ? 1 : 0;
  }

  @override
  void dispose() {
    widget.controller.search.removeListener(_onSearch);
    _shown.dispose();
    super.dispose();
  }

  void _onSearch() {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _shown.value = _isOpen ? 1 : 0;
    } else if (_isOpen) {
      _shown.forward();
    } else {
      _shown.reverse();
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _shown,
    builder: (context, child) {
      if (_shown.isDismissed) return const SizedBox.shrink();
      final risen = Curves.linearToEaseOut.transform(_shown.value);
      return IgnorePointer(
        ignoring: !_isOpen,
        child: FractionalTranslation(
          translation: Offset(0, 1 - risen),
          child: Opacity(opacity: risen.clamp(0, 1), child: child),
        ),
      );
    },
    child: _bar(),
  );

  Widget _bar() {
    final FileBrowserSearchField(:controller, :skin) = widget;
    final FileSearchFieldStyle(
      :height,
      :margin,
      :closeGap,
      :glyphExtent,
      :loupeStart,
    ) = controller.policy.searchField;
    return Padding(
      padding: margin,
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: skin.tokens.field,
                  borderRadius: BorderRadius.circular(height / 2),
                ),
                child: Stack(
                  children: [
                    if (loupeStart != null)
                      PositionedDirectional(
                        start: loupeStart,
                        top: 0,
                        bottom: 0,
                        child: IconTheme(
                          data: IconThemeData(
                            size: glyphExtent,
                            color: skin.tokens.icon,
                          ),
                          child: Builder(
                            builder: (context) => Center(
                              child: skin.glyph(
                                context,
                                FileBrowserGlyph.search,
                              ),
                            ),
                          ),
                        ),
                      ),
                    Positioned.fill(
                      child: FileSearchInput(
                        controller: controller,
                        skin: skin,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(width: closeGap),
            DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: skin.tokens.buttonFill,
              ),
              child: FileGlyphButton(
                glyph: FileBrowserGlyph.close,
                label: skin.labels.closeSearch,
                size: Size.square(height),
                glyphExtent: glyphExtent,
                skin: skin,
                onTap: controller.closeSearch,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The text of a search field and the button that empties it: what the
/// header's field and the bottom one share.
class FileSearchInput extends StatefulWidget {
  /// Creates the input of [controller].
  const FileSearchInput({
    required this.controller,
    required this.skin,
    super.key,
  });

  /// The browser.
  final FileBrowserController controller;

  /// Colours, words, glyphs and press feedback.
  final FileBrowserSkin skin;

  @override
  State<FileSearchInput> createState() => _FileSearchInputState();
}

class _FileSearchInputState extends State<FileSearchInput> {
  late final TextEditingController _text = TextEditingController(
    text: widget.controller.query.value,
  );
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _listen(widget.controller);
  }

  @override
  void didUpdateWidget(FileSearchInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    _unlisten(oldWidget.controller);
    _listen(widget.controller);
    _onQuery();
  }

  @override
  void dispose() {
    _unlisten(widget.controller);
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _listen(FileBrowserController browser) {
    browser.query.addListener(_onQuery);
    browser.search.addListener(_onSearch);
  }

  void _unlisten(FileBrowserController browser) {
    browser.query.removeListener(_onQuery);
    browser.search.removeListener(_onSearch);
  }

  // The query changed elsewhere (the search was closed); what the user types
  // is there already.
  void _onQuery() {
    final query = widget.controller.query.value;
    if (query != _text.text) _text.text = query;
  }

  void _onSearch() {
    if (!widget.controller.search.value.isOpen) _focus.unfocus();
  }

  void _clear() {
    widget.controller.typeQuery('');
    _focus.requestFocus();
  }

  // The search key hides the keyboard once there is something to look at.
  void _submit() {
    if (_text.text.trim().isNotEmpty) _focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final FileBrowserSkin(:tokens, :labels) = widget.skin;
    final style = widget.controller.policy.searchField;
    final text = MpxTextRoot.styleOf(context).merge(style.textStyle);
    return Row(
      children: [
        SizedBox(width: style.textStart),
        Expanded(
          child: Material(
            type: MaterialType.transparency,
            child: TextField(
              controller: _text,
              focusNode: _focus,
              autofocus: true,
              onChanged: widget.controller.typeQuery,
              onEditingComplete: _submit,
              textInputAction: TextInputAction.search,
              autocorrect: false,
              cursorColor: tokens.cursor,
              cursorWidth: style.cursorWidth,
              style: text.copyWith(color: tokens.fieldText),
              decoration: InputDecoration.collapsed(
                hintText: labels.search,
                hintStyle: text.copyWith(color: tokens.fieldHint),
              ),
            ),
          ),
        ),
        ValueListenableBuilder(
          valueListenable: _text,
          builder: (context, value, child) => AnimatedSwitcher(
            duration: style.clearDuration,
            switchInCurve: Curves.decelerate,
            switchOutCurve: Curves.decelerate.flipped,
            transitionBuilder: (child, shown) => ScaleTransition(
              scale: shown,
              child: RotationTransition(
                // An eighth of a turn, to rest.
                turns: Tween<double>(begin: -0.125, end: 0).animate(shown),
                child: FadeTransition(opacity: shown, child: child),
              ),
            ),
            child: value.text.isEmpty
                ? SizedBox(width: style.clearExtent, height: style.height)
                : child,
          ),
          child: FileGlyphButton(
            glyph: style.clearGlyph,
            color: tokens.fieldHint,
            label: labels.clearSearch,
            size: Size(style.clearExtent, style.height),
            glyphExtent: style.glyphExtent,
            skin: widget.skin,
            onTap: _clear,
          ),
        ),
      ],
    );
  }
}

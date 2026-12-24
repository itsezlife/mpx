import 'package:flutter/widgets.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/src/files/file_browser_controller.dart';
import 'package:mpx_ui/src/files/file_browser_glyph.dart';
import 'package:mpx_ui/src/files/file_browser_level.dart';
import 'package:mpx_ui/src/files/file_browser_policy.dart';
import 'package:mpx_ui/src/files/file_browser_search_field.dart';
import 'package:mpx_ui/src/files/file_browser_skin.dart';
import 'package:mpx_ui/src/files/file_browser_style.dart';
import 'package:mpx_ui/src/files/file_glyph_button.dart';
import 'package:mpx_ui/src/files/file_tap_guard.dart';
import 'package:mpx_ui/src/text/mpx_text_root.dart';

/// The header of a file browser: back, the shown level's title, and the
/// search and sort buttons where the policy offers them.
///
/// Where the policy puts the search field in the header, it takes the
/// title's place while the search is open, and back closes it; the header
/// then needs what `FileBrowserSearchField` needs above it. The search and
/// sort buttons are gone while a search is open and on the gallery level.
///
/// It is [FileHeaderStyle.height] high and draws no background of its own.
class FileBrowserHeader extends StatefulWidget {
  /// Creates the header of [controller].
  const FileBrowserHeader({
    required this.controller,
    required this.skin,
    this.onBack,
    this.title,
    super.key,
  });

  /// The browser.
  final FileBrowserController controller;

  /// Colours, words, glyphs and press feedback.
  final FileBrowserSkin skin;

  /// What back does at the root, where there is nothing left to undo; null
  /// for no button there. A burst of taps does it once.
  final VoidCallback? onBack;

  /// Builds the title of a level (an album switcher over the gallery's);
  /// null, or an answer of null, for the level's name.
  final Widget? Function(BuildContext context, FileBrowserLevel level)? title;

  @override
  State<FileBrowserHeader> createState() => _FileBrowserHeaderState();
}

class _FileBrowserHeaderState extends State<FileBrowserHeader> {
  final FileTapGuard _hostBack = FileTapGuard();

  @override
  void dispose() {
    _hostBack.dispose();
    super.dispose();
  }

  void _back() {
    if (widget.controller.back()) return;
    if (widget.onBack case final onBack?) _hostBack.run(onBack);
  }

  @override
  Widget build(BuildContext context) {
    final FileBrowserHeader(:controller, :skin) = widget;
    final style = controller.policy.header;
    return MpxTextRoot.wrap(
      context,
      SizedBox(
        height: style.height,
        child: ListenableBuilder(
          listenable: Listenable.merge([
            controller.levels,
            controller.search,
            controller.searchOffered,
            controller.canGoBack,
            controller.sort,
          ]),
          builder: (context, _) => _bar(context, style, skin),
        ),
      ),
    );
  }

  Widget _bar(
    BuildContext context,
    FileHeaderStyle style,
    FileBrowserSkin skin,
  ) {
    final browser = widget.controller;
    final searching = browser.search.value.isOpen;
    final inField =
        searching &&
        browser.policy.searchPlacement == FileSearchPlacement.header;
    final hasBack = browser.canGoBack.value || widget.onBack != null;
    final end = _endButtons(style, skin, searching: searching);
    final start = hasBack ? style.titleStart : style.titleStartAlone;
    final endWidth = end.isEmpty
        ? style.edge
        : style.edge * 2 +
              style.buttonExtent +
              style.buttonPitch * (end.length - 1);
    final Widget middle = inField
        ? Padding(
            key: const ValueKey('mpx-file-header-field'),
            padding: EdgeInsetsDirectional.only(
              start: hasBack ? style.edge * 2 + style.buttonExtent : style.edge,
            ),
            child: FileSearchInput(controller: browser, skin: skin),
          )
        : Padding(
            key: ObjectKey(browser.level),
            padding: style.centresTitle
                ? EdgeInsets.symmetric(
                    horizontal: endWidth > start ? endWidth : start,
                  )
                : EdgeInsetsDirectional.only(start: start, end: endWidth),
            child: Align(
              alignment: style.centresTitle
                  ? Alignment.center
                  : AlignmentDirectional.centerStart,
              child: _title(context, skin, browser.level),
            ),
          );
    return Stack(
      children: [
        Positioned.fill(
          child: AnimatedSwitcher(
            duration: style.searchFade,
            layoutBuilder: (current, previous) => Stack(
              fit: StackFit.expand,
              children: [
                // What leaves is neither tapped nor read; it is wrapped as
                // what stays is, so it keeps its state on the way out.
                for (final child in [...previous, ?current])
                  ExcludeSemantics(
                    key: child.key,
                    excluding: child != current,
                    child: IgnorePointer(
                      ignoring: child != current,
                      child: child,
                    ),
                  ),
              ],
            ),
            transitionBuilder: (child, shown) => FadeTransition(
              opacity: shown,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.95, end: 1).animate(shown),
                child: child,
              ),
            ),
            child: middle,
          ),
        ),
        if (hasBack)
          PositionedDirectional(
            start: style.edge,
            top: (style.height - style.buttonExtent) / 2,
            child: _pill(
              skin,
              FileGlyphButton(
                glyph: style.closesAtRoot && !browser.canGoBack.value
                    ? FileBrowserGlyph.close
                    : FileBrowserGlyph.back,
                label: skin.labels.back,
                size: Size.square(style.buttonExtent),
                glyphExtent: style.glyphExtent,
                skin: skin,
                onTap: _back,
              ),
            ),
          ),
        if (end.isNotEmpty)
          PositionedDirectional(
            end: style.edge,
            top: (style.height - style.buttonExtent) / 2,
            child: _pill(
              skin,
              SizedBox(
                width:
                    style.buttonExtent + style.buttonPitch * (end.length - 1),
                height: style.buttonExtent,
                child: Stack(
                  children: [
                    for (final (index, button) in end.indexed)
                      PositionedDirectional(
                        start: style.buttonPitch * index,
                        child: button,
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _pill(FileBrowserSkin skin, Widget child) => DecoratedBox(
    decoration: ShapeDecoration(
      color: skin.tokens.buttonFill,
      shape: const StadiumBorder(),
    ),
    child: child,
  );

  Widget _title(
    BuildContext context,
    FileBrowserSkin skin,
    FileBrowserLevel level,
  ) {
    if (widget.title?.call(context, level) case final title?) return title;
    return FileBrowserTitle(
      controller: widget.controller,
      skin: skin,
      level: level,
    );
  }

  List<Widget> _endButtons(
    FileHeaderStyle style,
    FileBrowserSkin skin, {
    required bool searching,
  }) {
    final browser = widget.controller;
    if (searching || browser.level is FileBrowserLevel$Gallery) return const [];
    FileGlyphButton button(
      FileBrowserGlyph glyph,
      String label,
      VoidCallback onTap,
    ) => FileGlyphButton(
      glyph: glyph,
      label: label,
      size: Size.square(style.buttonExtent),
      glyphExtent: style.glyphExtent,
      skin: skin,
      onTap: onTap,
    );
    return [
      if (browser.searchOffered.value)
        button(FileBrowserGlyph.search, skin.labels.search, browser.openSearch),
      // The button stands for the order it leads to.
      if (browser.policy.offersSort)
        switch (browser.sort.value) {
          FileSort.name => button(
            FileBrowserGlyph.sortByDate,
            skin.labels.sortByDate,
            browser.toggleSort,
          ),
          FileSort.date => button(
            FileBrowserGlyph.sortByName,
            skin.labels.sortByName,
            browser.toggleSort,
          ),
        },
    ];
  }
}

/// The name of a level as a `FileBrowserHeader` draws it, for a host's own
/// title of that level to fall back on (the gallery's before its albums are
/// read).
class FileBrowserTitle extends StatelessWidget {
  /// Creates the title of [level].
  const FileBrowserTitle({
    required this.controller,
    required this.skin,
    required this.level,
    super.key,
  });

  /// The browser.
  final FileBrowserController controller;

  /// The words and the colour.
  final FileBrowserSkin skin;

  /// The level named.
  final FileBrowserLevel level;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    header: true,
    child: Text(
      skin.labels.titleOf(level),
      style: controller.policy.header.titleStyle.copyWith(
        color: skin.tokens.title,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );
}

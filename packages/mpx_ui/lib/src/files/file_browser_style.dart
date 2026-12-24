import 'package:flutter/widgets.dart';
import 'package:mpx_ui/src/files/file_browser_glyph.dart';
import 'package:mpx_ui/src/files/file_level_transition.dart';
import 'package:mpx_ui/src/files/file_row_style.dart';

/// How a file browser looks on one platform: its measures, its type and the
/// form of its motion. The widgets take it with the skin; how the browser
/// behaves there is a `FileBrowserPolicy`.
///
/// | | [$Android] | [$IOS] |
/// | --- | --- | --- |
/// | Roots and folders | on discs, two lines | in the accent, one line |
/// | Section header | in the card | over the card, in capitals |
/// | Title | at the start | in the middle |
/// | Level change | slide and fade | push |
///
/// A host starts from a preset and changes parts with [copyWith].
@immutable
final class FileBrowserStyle {
  /// Creates a style.
  const FileBrowserStyle({
    required this.levelTransition,
    required this.row,
    required this.section,
    required this.folderRow,
    required this.header,
    required this.searchField,
    required this.placeholder,
    required this.notice,
  });

  /// Android's look.
  static const FileBrowserStyle $Android = FileBrowserStyle(
    levelTransition: FileLevelTransition.slideFade(
      curve: Curves.ease,
      shift: 150,
      coveredScale: 0.95,
    ),
    row: FileRowStyle.$Android,
    section: FileSectionStyle(
      inset: 12,
      radius: 16,
      gap: 12,
      header: FileSectionHeaderStyle(
        height: 40,
        start: 20,
        top: 7,
        textStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
      ),
      resultsHeader: FileSectionHeaderStyle(
        height: 32,
        start: 16,
        top: 0,
        textStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
        inCard: false,
      ),
      folderDividerStart: 72,
    ),
    folderRow: FileFolderRowStyle(
      height: 64,
      glyphStart: 15,
      discExtent: 42,
      glyphExtent: 28,
      textStart: 72,
      textGap: 4,
      endInset: 8,
      titleStyle: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.bold,
        height: 21 / 16,
      ),
      subtitleStyle: TextStyle(fontSize: 13, height: 17 / 13),
      onDisc: true,
      textLift: 4,
      showsSubtitle: true,
    ),
    header: FileHeaderStyle(
      height: 56,
      buttonExtent: 46,
      buttonPitch: 38,
      glyphExtent: 24,
      edge: 6,
      titleStart: 76,
      titleStartAlone: 24,
      titleStyle: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
      centresTitle: false,
      searchFade: Duration(milliseconds: 150),
    ),
    searchField: FileSearchFieldStyle(
      height: 46,
      margin: EdgeInsets.zero,
      textStyle: TextStyle(fontSize: 18),
      textStart: 6,
      clearExtent: 48,
      glyphExtent: 24,
      cursorWidth: 1.5,
      clearGlyph: FileBrowserGlyph.close,
    ),
    placeholder: FilePlaceholderStyle(
      rows: 16,
      searchRows: 16,
      rowHeight: 56,
      tileExtent: 40,
      tileStart: 12,
      tileTop: 8,
      tileRadius: 4,
      lineStart: 68,
      lineHeight: 8,
      nameWidth: 72,
      nameTop: 12,
      subtitleWidth: 192,
      subtitleTop: 34,
    ),
    notice: FileNoticeStyle(
      glyphExtent: 117,
      titleStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
      textStyle: TextStyle(fontSize: 14),
      titleGap: 12,
      textGap: 8,
      inset: 46,
    ),
  );

  /// iOS's look.
  static const FileBrowserStyle $IOS = FileBrowserStyle(
    levelTransition: FileLevelTransition.push(
      curve: Curves.linearToEaseOut,
      coveredShift: 0.3,
      coveredDim: 0.15,
    ),
    row: FileRowStyle.$IOS,
    section: FileSectionStyle(
      inset: 16,
      radius: 26,
      gap: 24,
      maxWidth: 674,
      header: FileSectionHeaderStyle(
        height: 28,
        start: 15,
        top: 0,
        textStyle: TextStyle(fontSize: 13),
        inCard: false,
        upperCase: true,
        alignsWithCard: true,
        gap: 28,
      ),
      resultsHeader: FileSectionHeaderStyle(
        height: 28,
        start: 15,
        top: 0,
        textStyle: TextStyle(fontSize: 13),
        inCard: false,
        upperCase: true,
        alignsWithCard: true,
        gap: 28,
      ),
      folderDividerStart: 59,
      fileDividerStart: 65,
      dividerEnd: 16,
    ),
    folderRow: FileFolderRowStyle(
      height: 50,
      glyphStart: 1,
      discExtent: 58,
      glyphExtent: 30,
      textStart: 59,
      textGap: 0,
      endInset: 16,
      titleStyle: TextStyle(fontSize: 17, height: 20 / 17),
      subtitleStyle: TextStyle(fontSize: 14, height: 16 / 14),
      onDisc: false,
      showsSubtitle: false,
    ),
    header: FileHeaderStyle(
      height: 60,
      buttonExtent: 44,
      buttonPitch: 44,
      glyphExtent: 30,
      edge: 16,
      titleStart: 68,
      titleStartAlone: 68,
      titleStyle: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      centresTitle: true,
      closesAtRoot: true,
      searchFade: Duration(milliseconds: 300),
    ),
    searchField: FileSearchFieldStyle(
      height: 48,
      margin: EdgeInsets.symmetric(horizontal: 11, vertical: 10),
      textStyle: TextStyle(fontSize: 17),
      textStart: 41,
      clearExtent: 44,
      glyphExtent: 24,
      cursorWidth: 2,
      clearGlyph: FileBrowserGlyph.clear,
      loupeStart: 11,
      closeGap: 10,
    ),
    placeholder: FilePlaceholderStyle(
      rows: 11,
      searchRows: 16,
      rowHeight: 59,
      tileExtent: 40,
      tileStart: 12,
      tileTop: 10,
      tileRadius: 12,
      lineStart: 65,
      lineHeight: 8,
      nameWidth: 120,
      nameTop: 17,
      subtitleWidth: 60,
      subtitleTop: 35,
    ),
    notice: FileNoticeStyle(
      glyphExtent: 144,
      titleStyle: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      textStyle: TextStyle(fontSize: 15),
      titleGap: 12,
      textGap: 8,
      inset: 20,
    ),
  );

  /// [$IOS] on iOS and macOS, [$Android] elsewhere.
  static FileBrowserStyle forPlatform(TargetPlatform platform) =>
      switch (platform) {
        TargetPlatform.iOS || TargetPlatform.macOS => $IOS,
        _ => $Android,
      };

  /// How one level gives way to another.
  final FileLevelTransition levelTransition;

  /// The measures of a file row.
  final FileRowStyle row;

  /// The shape of a section.
  final FileSectionStyle section;

  /// The measures of a root, a folder or an action as a row.
  final FileFolderRowStyle folderRow;

  /// The measures of the header.
  final FileHeaderStyle header;

  /// The measures of the search field.
  final FileSearchFieldStyle searchField;

  /// The rows that stand for files still loading.
  final FilePlaceholderStyle placeholder;

  /// The measures of a state in place of files.
  final FileNoticeStyle notice;

  /// This style with the given parts changed.
  FileBrowserStyle copyWith({
    FileLevelTransition? levelTransition,
    FileRowStyle? row,
    FileSectionStyle? section,
    FileFolderRowStyle? folderRow,
    FileHeaderStyle? header,
    FileSearchFieldStyle? searchField,
    FilePlaceholderStyle? placeholder,
    FileNoticeStyle? notice,
  }) => FileBrowserStyle(
    levelTransition: levelTransition ?? this.levelTransition,
    row: row ?? this.row,
    section: section ?? this.section,
    folderRow: folderRow ?? this.folderRow,
    header: header ?? this.header,
    searchField: searchField ?? this.searchField,
    placeholder: placeholder ?? this.placeholder,
    notice: notice ?? this.notice,
  );
}

/// The shape of a file browser's sections: cards on the browser's
/// background, with their headers and the lines between their rows.
@immutable
final class FileSectionStyle {
  /// Creates a style.
  const FileSectionStyle({
    required this.inset,
    required this.radius,
    required this.gap,
    required this.header,
    required this.resultsHeader,
    required this.folderDividerStart,
    this.fileDividerStart,
    this.dividerEnd = 0,
    this.maxWidth = double.infinity,
  });

  /// The space at a card's sides, in logical pixels.
  final double inset;

  /// A card's corners.
  final double radius;

  /// The space above a card that has no header over it, and under the last.
  final double gap;

  /// The widest a card gets; a wider browser centres it.
  final double maxWidth;

  /// The header of the recent files.
  final FileSectionHeaderStyle header;

  /// The header of a section of remote results.
  final FileSectionHeaderStyle resultsHeader;

  /// Where the line under a root, folder or action row starts.
  final double folderDividerStart;

  /// Where the line under a file row starts; null for no line.
  final double? fileDividerStart;

  /// How far before the card's end the lines stop.
  final double dividerEnd;

  /// The card's inset in a browser [width] wide.
  double insetIn(double width) {
    final centred = (width - maxWidth) / 2;
    return centred > inset ? centred.floorToDouble() : inset;
  }
}

/// A section's title.
@immutable
final class FileSectionHeaderStyle {
  /// Creates a style.
  const FileSectionHeaderStyle({
    required this.height,
    required this.start,
    required this.top,
    required this.textStyle,
    this.inCard = true,
    this.upperCase = false,
    this.alignsWithCard = false,
    this.gap = 0,
  });

  /// The header's height; more when a larger text scale needs it.
  final double height;

  /// The space at the title's sides.
  final double start;

  /// The space above the box the title is centred in.
  final double top;

  /// The title's type.
  final TextStyle textStyle;

  /// Whether the header is the card's first row; otherwise it stands over
  /// the card.
  final bool inCard;

  /// Whether the title is in capitals.
  final bool upperCase;

  /// Whether a header over its card is inset as the card is; otherwise it
  /// spans the browser.
  final bool alignsWithCard;

  /// The space above a header that stands over its card.
  final double gap;
}

/// The measures of a root, a folder or a host's action as a row.
@immutable
final class FileFolderRowStyle {
  /// Creates a style.
  const FileFolderRowStyle({
    required this.height,
    required this.glyphStart,
    required this.discExtent,
    required this.glyphExtent,
    required this.textStart,
    required this.textGap,
    required this.endInset,
    required this.titleStyle,
    required this.subtitleStyle,
    required this.onDisc,
    required this.showsSubtitle,
    this.textLift = 0,
  });

  /// The row's height; more when a larger text scale needs it.
  final double height;

  /// Where the glyph's box starts.
  final double glyphStart;

  /// The side of the glyph's box, and the disc's diameter.
  final double discExtent;

  /// The glyph's side.
  final double glyphExtent;

  /// Where the texts start.
  final double textStart;

  /// The space between the title and the subtitle.
  final double textGap;

  /// How much more space is under the two lines than above them.
  final double textLift;

  /// The space after the texts.
  final double endInset;

  /// The title's type.
  final TextStyle titleStyle;

  /// The subtitle's type.
  final TextStyle subtitleStyle;

  /// Whether the glyph stands on a coloured disc; otherwise the glyph and
  /// the title take the accent.
  final bool onDisc;

  /// Whether the row has a line under its title.
  final bool showsSubtitle;
}

/// The measures of a file browser's header.
@immutable
final class FileHeaderStyle {
  /// Creates a style.
  const FileHeaderStyle({
    required this.height,
    required this.buttonExtent,
    required this.buttonPitch,
    required this.glyphExtent,
    required this.edge,
    required this.titleStart,
    required this.titleStartAlone,
    required this.titleStyle,
    required this.centresTitle,
    required this.searchFade,
    this.closesAtRoot = false,
  });

  /// The header's height.
  final double height;

  /// A round button's diameter.
  final double buttonExtent;

  /// From one end button to the next.
  final double buttonPitch;

  /// A button's glyph.
  final double glyphExtent;

  /// From the header's edge to its first button.
  final double edge;

  /// Where the title starts beside the back button.
  final double titleStart;

  /// Where the title starts without one.
  final double titleStartAlone;

  /// The title's type.
  final TextStyle titleStyle;

  /// Whether the title stands in the header's middle.
  final bool centresTitle;

  /// Whether the host's back at the root is drawn as a cross.
  final bool closesAtRoot;

  /// How long the title and the search field take to change places.
  final Duration searchFade;
}

/// The measures of a file browser's search field.
@immutable
final class FileSearchFieldStyle {
  /// Creates a style.
  const FileSearchFieldStyle({
    required this.height,
    required this.margin,
    required this.textStyle,
    required this.textStart,
    required this.clearExtent,
    required this.glyphExtent,
    required this.cursorWidth,
    required this.clearGlyph,
    this.clearDuration = const Duration(milliseconds: 180),
    this.enterDuration = const Duration(milliseconds: 400),
    this.loupeStart,
    this.closeGap = 0,
  });

  /// The field's height.
  final double height;

  /// The space around the field and its close button.
  final EdgeInsets margin;

  /// The query's and the hint's type.
  final TextStyle textStyle;

  /// Where the text starts in the field.
  final double textStart;

  /// The clear button's width.
  final double clearExtent;

  /// The clear, search and close glyphs.
  final double glyphExtent;

  /// The cursor's width.
  final double cursorWidth;

  /// The clear button's picture.
  final FileBrowserGlyph clearGlyph;

  /// How long the clear button takes to come and go.
  final Duration clearDuration;

  /// How long a field at the bottom takes to come up and go down.
  final Duration enterDuration;

  /// Where the search glyph starts in the field; null for none.
  final double? loupeStart;

  /// Between the field and the close button beside it.
  final double closeGap;

  /// The field with the space above and below it: what it covers of a list
  /// under it.
  double get outerHeight => height + margin.vertical;
}

/// The rows a file browser draws while files load.
@immutable
final class FilePlaceholderStyle {
  /// Creates a style.
  const FilePlaceholderStyle({
    required this.rows,
    required this.searchRows,
    required this.rowHeight,
    required this.tileExtent,
    required this.tileStart,
    required this.tileTop,
    required this.tileRadius,
    required this.lineStart,
    required this.lineHeight,
    required this.nameWidth,
    required this.nameTop,
    required this.subtitleWidth,
    required this.subtitleTop,
    this.sweep = const Duration(milliseconds: 1300),
  });

  /// How many stand for the recent files or a folder.
  final int rows;

  /// How many stand for remote results.
  final int searchRows;

  /// A row's height.
  final double rowHeight;

  /// The tile's side.
  final double tileExtent;

  /// The tile's distance from the row's leading edge.
  final double tileStart;

  /// The tile's distance from the row's top.
  final double tileTop;

  /// The tile's corners.
  final double tileRadius;

  /// Where both lines start.
  final double lineStart;

  /// How thick a line is.
  final double lineHeight;

  /// The width of the name's line.
  final double nameWidth;

  /// The name's line, from the row's top.
  final double nameTop;

  /// The width of the subtitle's line.
  final double subtitleWidth;

  /// The subtitle's line, from the row's top.
  final double subtitleTop;

  /// How long the light takes to cross the rows.
  final Duration sweep;
}

/// The measures of a state in place of files: an empty folder, no results.
@immutable
final class FileNoticeStyle {
  /// Creates a style.
  const FileNoticeStyle({
    required this.glyphExtent,
    required this.titleStyle,
    required this.textStyle,
    required this.titleGap,
    required this.textGap,
    required this.inset,
  });

  /// The glyph's side.
  final double glyphExtent;

  /// The title's type.
  final TextStyle titleStyle;

  /// The type of the text under it.
  final TextStyle textStyle;

  /// Between the glyph and the title.
  final double titleGap;

  /// Between the title and the text.
  final double textGap;

  /// The space at the sides.
  final double inset;
}

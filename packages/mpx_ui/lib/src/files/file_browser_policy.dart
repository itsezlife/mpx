import 'package:flutter/widgets.dart';
import 'package:mpx_ui/src/files/file_browser_glyph.dart';
import 'package:mpx_ui/src/files/file_browser_style.dart';
import 'package:mpx_ui/src/files/file_browser_taps.dart';
import 'package:mpx_ui/src/files/file_level_transition.dart';
import 'package:mpx_ui/src/files/file_row_style.dart';
import 'package:mpx_ui/src/library/library_grid_policy.dart';

/// What a tap on a file does while nothing is selected.
enum FileTapAction {
  /// Toggles it in the selection.
  toggle,

  /// Delivers it at once; a long press offers to select instead.
  deliver,
}

/// What becomes of the files the system file picker returns.
enum SystemPickResult {
  /// They join the selection.
  join,

  /// They are delivered at once.
  deliver,
}

/// Where a file browser's search field sits.
enum FileSearchPlacement {
  /// In the header, in place of the title.
  header,

  /// At the bottom, over the keyboard.
  bottom,
}

/// What a file's subtitle says.
enum FileSubtitleForm {
  /// Its size.
  size,

  /// Its size and its date.
  sizeAndDate,
}

/// What an open search shows before anything is typed.
enum FileNoQueryForm {
  /// The level it was opened on.
  level,

  /// Nothing: the list is hidden, and a tap there closes the search.
  hiddenList,
}

/// When a file browser shows its search button.
@immutable
sealed class FileSearchButtonRule {
  const FileSearchButtonRule();

  /// At the root always, in a folder when it has files.
  const factory FileSearchButtonRule.whereFiles() =
      FileSearchButtonRule$WhereFiles;

  /// Where there are more files than [count], or while they load; never
  /// while selecting.
  const factory FileSearchButtonRule.above(int count) =
      FileSearchButtonRule$Above;

  /// Whether the button shows over a level with [files] files (the recent
  /// ones at the root).
  bool shows({
    required bool atRoot,
    required int files,
    required bool loading,
    required bool selecting,
  }) => switch (this) {
    FileSearchButtonRule$WhereFiles() => atRoot || files > 0,
    FileSearchButtonRule$Above(:final count) =>
      !selecting && (loading || files > count),
  };
}

/// [FileSearchButtonRule.whereFiles].
final class FileSearchButtonRule$WhereFiles extends FileSearchButtonRule {
  /// Creates the rule.
  const FileSearchButtonRule$WhereFiles();
}

/// [FileSearchButtonRule.above].
final class FileSearchButtonRule$Above extends FileSearchButtonRule {
  /// Creates the rule.
  const FileSearchButtonRule$Above(this.count);

  /// The most files that need no search.
  final int count;
}

/// How a file browser behaves on one platform, and the measures it is
/// drawn with.
///
/// | | [$Android] | [$IOS] |
/// | --- | --- | --- |
/// | A tap on a file | toggles it | delivers it; a long press offers to select |
/// | A system pick | joins the selection | joins the selection |
/// | Search field | in the header | at the bottom |
/// | Search button | at the root, or where there are files | above ten files, or while they load |
/// | Sort | offered | not offered |
/// | Subtitle | size | size and date; size in search |
/// | Nothing typed | the level | a hidden list |
/// | Level change | slide and fade | push |
/// | Gallery level | Android's grid | iOS's grid |
///
/// A host starts from a preset and changes values with [copyWith]. What the
/// user's actions lead to is [outcomeOf].
@immutable
final class FileBrowserPolicy {
  /// Creates a policy.
  const FileBrowserPolicy({
    required this.tapAction,
    required this.systemPick,
    required this.searchPlacement,
    required this.searchButton,
    required this.localSearchDebounce,
    required this.remoteSearchDebounce,
    required this.offersSort,
    required this.subtitle,
    required this.searchSubtitle,
    required this.noQuery,
    required this.levelTransition,
    required this.row,
    required this.section,
    required this.folderRow,
    required this.header,
    required this.searchField,
    required this.placeholder,
    required this.notice,
    required this.grid,
  });

  /// Android's values.
  static const FileBrowserPolicy $Android = FileBrowserPolicy(
    tapAction: FileTapAction.toggle,
    systemPick: SystemPickResult.join,
    searchPlacement: FileSearchPlacement.header,
    searchButton: FileSearchButtonRule.whereFiles(),
    localSearchDebounce: Duration(milliseconds: 300),
    remoteSearchDebounce: Duration(milliseconds: 350),
    offersSort: true,
    subtitle: FileSubtitleForm.size,
    searchSubtitle: FileSubtitleForm.size,
    noQuery: FileNoQueryForm.level,
    levelTransition: FileLevelTransition.slideFade(
      duration: Duration(milliseconds: 220),
      reverseDuration: Duration(milliseconds: 200),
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
    grid: LibraryGridPolicy.$Android,
  );

  /// iOS's values.
  static const FileBrowserPolicy $IOS = FileBrowserPolicy(
    tapAction: FileTapAction.deliver,
    systemPick: SystemPickResult.join,
    searchPlacement: FileSearchPlacement.bottom,
    searchButton: FileSearchButtonRule.above(10),
    localSearchDebounce: Duration(milliseconds: 300),
    remoteSearchDebounce: Duration(milliseconds: 600),
    offersSort: false,
    subtitle: FileSubtitleForm.sizeAndDate,
    searchSubtitle: FileSubtitleForm.size,
    noQuery: FileNoQueryForm.hiddenList,
    levelTransition: FileLevelTransition.push(
      duration: Duration(milliseconds: 500),
      reverseDuration: Duration(milliseconds: 500),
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
    grid: LibraryGridPolicy.$IOS,
  );

  /// [$IOS] on iOS and macOS, [$Android] elsewhere.
  static FileBrowserPolicy forPlatform(TargetPlatform platform) =>
      switch (platform) {
        TargetPlatform.iOS || TargetPlatform.macOS => $IOS,
        _ => $Android,
      };

  /// What a tap on a file does while nothing is selected.
  final FileTapAction tapAction;

  /// What becomes of the files the system file picker returns.
  final SystemPickResult systemPick;

  /// Where the search field sits.
  final FileSearchPlacement searchPlacement;

  /// When the search button shows.
  final FileSearchButtonRule searchButton;

  /// How long the query rests before the browser searches its own files.
  final Duration localSearchDebounce;

  /// How long the query rests before the host's search source is asked.
  final Duration remoteSearchDebounce;

  /// Whether the user may switch the sort.
  final bool offersSort;

  /// What a file's subtitle says in a level.
  final FileSubtitleForm subtitle;

  /// What a file's subtitle says among search results.
  final FileSubtitleForm searchSubtitle;

  /// What an open search shows before anything is typed.
  final FileNoQueryForm noQuery;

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

  /// The platform form of the media library's grid, on the gallery level.
  final LibraryGridPolicy grid;

  /// What the browser does about [trigger] in [state]: the one place that
  /// says it, for every platform, state and trigger.
  ///
  /// | Trigger | Outcome |
  /// | --- | --- |
  /// | A tap on a file | *toggle*: toggle. *deliver*: deliver, or toggle while selecting |
  /// | A long press on a file | *toggle*: as a tap. *deliver*: offer to select, or toggle while selecting |
  /// | A tap on a gallery cell | toggle |
  /// | Any of these, opened for one file | deliver (under *deliver* a long press does nothing) |
  /// | Any of these on a file that is refused | refuse |
  /// | A system pick returned | [systemPick]'s; opened for one file, deliver |
  /// | Back | close the search, else leave the level, else the host's back |
  ///
  /// Every tap and long press is ignored while a level change runs and once
  /// the browser delivered. A system pick that returns during a level change
  /// still counts, so no picked file is lost; after a deliver it does not.
  FileBrowserOutcome outcomeOf(
    FileBrowserTrigger trigger,
    FileBrowserState state,
  ) => switch (trigger) {
    FileBrowserTrigger$SelectionEmptied() =>
      state.selectMode
          ? FileBrowserOutcome.stopSelecting
          : FileBrowserOutcome.nothing,
    FileBrowserTrigger$Back() when state.transitioning =>
      FileBrowserOutcome.nothing,
    FileBrowserTrigger$Back() when state.searchOpen =>
      FileBrowserOutcome.closeSearch,
    FileBrowserTrigger$Back() =>
      state.atRoot
          ? FileBrowserOutcome.hostBack
          : FileBrowserOutcome.leaveLevel,
    _ when state.delivered => FileBrowserOutcome.nothing,
    FileBrowserTrigger$SystemPickReturned() =>
      state.singleSelect || systemPick == SystemPickResult.deliver
          ? FileBrowserOutcome.deliver
          : FileBrowserOutcome.join,
    _ when state.transitioning => FileBrowserOutcome.nothing,
    FileBrowserTrigger$OnFile(isRefusal: true) => FileBrowserOutcome.refuse,
    FileBrowserTrigger$FileTap() => _fileTap(state),
    FileBrowserTrigger$FileLongPress() => switch (tapAction) {
      FileTapAction.toggle => _fileTap(state),
      FileTapAction.deliver when state.singleSelect =>
        FileBrowserOutcome.nothing,
      FileTapAction.deliver when state.isSelecting => FileBrowserOutcome.toggle,
      FileTapAction.deliver => FileBrowserOutcome.offerSelect,
    },
    FileBrowserTrigger$SelectChosen() => FileBrowserOutcome.startSelecting,
    FileBrowserTrigger$GalleryCellTap() =>
      state.singleSelect
          ? FileBrowserOutcome.deliver
          : FileBrowserOutcome.toggle,
    FileBrowserTrigger$FolderTap() => FileBrowserOutcome.enterLevel,
    FileBrowserTrigger$GalleryRootTap() => FileBrowserOutcome.enterGallery,
    FileBrowserTrigger$SystemRootTap() => FileBrowserOutcome.openSystemPicker,
    FileBrowserTrigger$RowLongPress() => FileBrowserOutcome.nothing,
  };

  FileBrowserOutcome _fileTap(FileBrowserState state) => switch (tapAction) {
    _ when state.singleSelect => FileBrowserOutcome.deliver,
    FileTapAction.deliver when !state.isSelecting => FileBrowserOutcome.deliver,
    _ => FileBrowserOutcome.toggle,
  };

  /// This policy with the given values changed.
  FileBrowserPolicy copyWith({
    FileTapAction? tapAction,
    SystemPickResult? systemPick,
    FileSearchPlacement? searchPlacement,
    FileSearchButtonRule? searchButton,
    Duration? localSearchDebounce,
    Duration? remoteSearchDebounce,
    bool? offersSort,
    FileSubtitleForm? subtitle,
    FileSubtitleForm? searchSubtitle,
    FileNoQueryForm? noQuery,
    FileLevelTransition? levelTransition,
    FileRowStyle? row,
    FileSectionStyle? section,
    FileFolderRowStyle? folderRow,
    FileHeaderStyle? header,
    FileSearchFieldStyle? searchField,
    FilePlaceholderStyle? placeholder,
    FileNoticeStyle? notice,
    LibraryGridPolicy? grid,
  }) => FileBrowserPolicy(
    tapAction: tapAction ?? this.tapAction,
    systemPick: systemPick ?? this.systemPick,
    searchPlacement: searchPlacement ?? this.searchPlacement,
    searchButton: searchButton ?? this.searchButton,
    localSearchDebounce: localSearchDebounce ?? this.localSearchDebounce,
    remoteSearchDebounce: remoteSearchDebounce ?? this.remoteSearchDebounce,
    offersSort: offersSort ?? this.offersSort,
    subtitle: subtitle ?? this.subtitle,
    searchSubtitle: searchSubtitle ?? this.searchSubtitle,
    noQuery: noQuery ?? this.noQuery,
    levelTransition: levelTransition ?? this.levelTransition,
    row: row ?? this.row,
    section: section ?? this.section,
    folderRow: folderRow ?? this.folderRow,
    header: header ?? this.header,
    searchField: searchField ?? this.searchField,
    placeholder: placeholder ?? this.placeholder,
    notice: notice ?? this.notice,
    grid: grid ?? this.grid,
  );
}

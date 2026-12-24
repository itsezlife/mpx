import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:mpx_ui/src/files/file_browser_taps.dart';
import 'package:mpx_ui/src/files/file_level_transition.dart';
import 'package:mpx_ui/src/files/file_row_style.dart';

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

/// The shape of a file browser's sections: cards on the browser's
/// background.
@immutable
final class FileSectionStyle {
  /// Creates a style.
  const FileSectionStyle({required this.inset, required this.radius});

  /// The space at a card's sides, in logical pixels.
  final double inset;

  /// A card's corners.
  final double radius;
}

/// How a file browser behaves on one platform, and the measures of its rows.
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
    section: FileSectionStyle(inset: 12, radius: 16),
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
      duration: Duration(milliseconds: 350),
      reverseDuration: Duration(milliseconds: 350),
      curve: Curves.linearToEaseOut,
      coveredShift: 1 / 3,
    ),
    row: FileRowStyle.$IOS,
    section: FileSectionStyle(inset: 16, radius: 26),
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
  );
}

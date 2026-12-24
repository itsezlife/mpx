import 'package:flutter/widgets.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/src/files/file_browser_glyph.dart';
import 'package:mpx_ui/src/files/file_browser_level.dart';
import 'package:mpx_ui/src/files/file_browser_notice.dart';
import 'package:mpx_ui/src/files/file_browser_policy.dart';
import 'package:mpx_ui/src/files/file_browser_style.dart';
import 'package:mpx_ui/src/files/file_press.dart';
import 'package:mpx_ui/src/files/file_row_style.dart';
import 'package:mpx_ui/src/files/file_size_labels.dart';

/// What a host gives a file browser's widgets to look and speak like its
/// own: the list, the header and the search field take the same one.
@immutable
final class FileBrowserSkin {
  /// Creates a skin.
  const FileBrowserSkin({
    required this.style,
    required this.labels,
    this.tokens = const FileBrowserTokens(),
    this.glyph = FileBrowserGlyph.stock,
    this.press,
    this.noticePicture,
  });

  /// The measures, the type and the form of the motion: the preset of the
  /// platform whose policy the controller has.
  final FileBrowserStyle style;

  /// The words.
  final FileBrowserLabels labels;

  /// The colours.
  final FileBrowserTokens tokens;

  /// The pictures.
  final FileBrowserGlyphBuilder glyph;

  /// The press feedback of the rows and buttons; null for the stock
  /// highlight.
  final FilePressBuilder? press;

  /// The host's picture for a stock notice, in place of its glyph and above
  /// the same words: it fills the square of [FileNoticeStyle.glyphExtent],
  /// which gets smaller where the space is short. Null, or an answer of
  /// null, for the glyph. A screen reader passes over it.
  final Widget? Function(BuildContext context, FileBrowserNotice notice)?
  noticePicture;
}

/// The colours of a file browser, from the host.
@immutable
final class FileBrowserTokens {
  /// Creates tokens.
  const FileBrowserTokens({
    this.row = const FileRowTokens(),
    this.background = const Color(0xFF000000),
    this.card = const Color(0xFF1C1C1D),
    this.divider = const Color(0x1FFFFFFF),
    this.sectionHeader = const Color(0xFF3390EC),
    this.resultsHeader = const Color(0xFF9E9E9E),
    this.resultsHeaderFill = const Color(0x00000000),
    this.accent = const Color(0xFF3390EC),
    this.storageDisc = const Color(0xFF60C255),
    this.removableDisc = const Color(0xFF459DF5),
    this.galleryDisc = const Color(0xFFF2C04B),
    this.folderDisc = const Color(0xFF5DAFEB),
    this.discForeground = const Color(0xFFFFFFFF),
    this.title = const Color(0xFFFFFFFF),
    this.icon = const Color(0xFFFFFFFF),
    this.buttonFill = const Color(0x00000000),
    this.field = const Color(0x00000000),
    this.fieldText = const Color(0xFFFFFFFF),
    this.fieldHint = const Color(0xFF9E9E9E),
    this.cursor = const Color(0xFF3390EC),
    this.placeholder = const Color(0x1AFFFFFF),
    this.placeholderLight = const Color(0x33FFFFFF),
    this.noticeGlyph = const Color(0xFF9E9E9E),
    this.noticeTitle = const Color(0xFFFFFFFF),
    this.noticeText = const Color(0xFF9E9E9E),
  });

  /// The rows' own.
  final FileRowTokens row;

  /// Behind the cards.
  final Color background;

  /// A card.
  final Color card;

  /// The line between two rows.
  final Color divider;

  /// The header of the recent files.
  final Color sectionHeader;

  /// The header of a section of remote results.
  final Color resultsHeader;

  /// Behind [resultsHeader].
  final Color resultsHeaderFill;

  /// Actions: a row without a disc, a notice's button.
  final Color accent;

  /// The disc of the device's storage.
  final Color storageDisc;

  /// The disc of a removable storage.
  final Color removableDisc;

  /// The disc of the gallery.
  final Color galleryDisc;

  /// The disc of a folder, and of any other root.
  final Color folderDisc;

  /// The glyph on a disc.
  final Color discForeground;

  /// The header's title.
  final Color title;

  /// The glyphs of the header and of the search field.
  final Color icon;

  /// Behind a header button, and the search field's close button.
  final Color buttonFill;

  /// Behind the search field.
  final Color field;

  /// The query.
  final Color fieldText;

  /// The hint of an empty search field.
  final Color fieldHint;

  /// The search field's cursor.
  final Color cursor;

  /// A row that stands for one still loading.
  final Color placeholder;

  /// The light that crosses the placeholders.
  final Color placeholderLight;

  /// The glyph of a notice (an empty folder, no results).
  final Color noticeGlyph;

  /// A notice's title.
  final Color noticeTitle;

  /// A notice's text.
  final Color noticeText;

  /// The disc of a root of [kind].
  Color discOf(FileRootKind kind) => switch (kind) {
    FileRootKind.deviceStorage => storageDisc,
    FileRootKind.removableStorage => removableDisc,
    FileRootKind.gallery => galleryDisc,
    FileRootKind.appFolder ||
    FileRootKind.systemFiles ||
    FileRootKind.host => folderDisc,
  };
}

/// A title with a line under it, or without one.
@immutable
final class FileBrowserText {
  /// Creates a text.
  const FileBrowserText(this.title, [this.subtitle]);

  /// The title.
  final String title;

  /// The line under it.
  final String? subtitle;
}

/// The host's words for a file browser.
@immutable
final class FileBrowserLabels {
  /// Creates labels.
  const FileBrowserLabels({
    required this.sizes,
    required this.title,
    required this.back,
    required this.search,
    required this.clearSearch,
    required this.closeSearch,
    required this.sortByDate,
    required this.sortByName,
    required this.rootOf,
    required this.pickedElsewhere,
    required this.recentFiles,
    required this.sentFiles,
    required this.filesByName,
    required this.loading,
    required this.noFiles,
    required this.emptyFolder,
    required this.noResults,
    required this.searchFailed,
    required this.noAccess,
    required this.allowAccess,
    this.openSettings,
    this.folder,
    this.dateOf,
  });

  /// The units of a file's size.
  final FileSizeLabels sizes;

  /// The header at the root.
  final String title;

  /// The back button.
  final String back;

  /// The search button, and the hint of an empty search field.
  final String search;

  /// The button that empties the search field.
  final String clearSearch;

  /// The button that closes the search.
  final String closeSearch;

  /// The sort button while it leads to the files by date.
  final String sortByDate;

  /// The sort button while it leads to the files by name.
  final String sortByName;

  /// The words for a root: its name, and what is in it. A folder level of a
  /// root without a name of its own takes its title from here too.
  final FileBrowserText Function(FileRoot root) rootOf;

  /// The line under a folder's name, or null for none.
  final String? folder;

  /// The header of the selected files that are not among the recent ones.
  final String pickedElsewhere;

  /// The header of recent files on the device, by date.
  final String recentFiles;

  /// The header of files sent before.
  final String sentFiles;

  /// The header of recent files by name.
  final String filesByName;

  /// What a screen reader says for files that load.
  final String loading;

  /// The root without a recent file.
  final FileBrowserText noFiles;

  /// A folder with nothing in it.
  final FileBrowserText emptyFolder;

  /// A search for `query` that found nothing.
  final FileBrowserText Function(String query) noResults;

  /// A search for `query` that the host's source could not run, where the
  /// browser's own files have no match.
  final FileBrowserText Function(String query) searchFailed;

  /// A root that does not open, by why.
  final FileBrowserText Function(FileRootAccess access) noAccess;

  /// The button that asks for access.
  final String allowAccess;

  /// The button that leads to the system's settings.
  final String? openSettings;

  /// The words for a file's date, or null to leave it out.
  final String Function(DateTime date)? dateOf;

  /// The header over recent files of [kind] in the order [sort].
  String recentsHeader(RecentFilesKind? kind, FileSort sort) =>
      switch ((kind, sort)) {
        (_, FileSort.name) => filesByName,
        (RecentFilesKind.sent, FileSort.date) => sentFiles,
        (_, FileSort.date) => recentFiles,
      };

  /// The line under [file]'s name, as [form] has it. A date the file or the
  /// host has no words for is left out.
  String subtitleOf(IntakeFile file, FileSubtitleForm form) {
    final size = sizes.format(file.size);
    return switch ((form, file.modified, dateOf)) {
      (FileSubtitleForm.sizeAndDate, final date?, final words?) =>
        '$size • ${words(date)}',
      _ => size,
    };
  }

  /// The words of [notice].
  FileBrowserText noticeOf(FileBrowserNotice notice) => switch (notice) {
    FileBrowserNotice$NoFiles() => noFiles,
    FileBrowserNotice$EmptyFolder() => emptyFolder,
    FileBrowserNotice$NoResults(:final query) => noResults(query),
    FileBrowserNotice$SearchFailed(:final query) => searchFailed(query),
    FileBrowserNotice$NoAccess(:final access) => noAccess(access),
  };

  /// The title of [level].
  String titleOf(FileBrowserLevel level) => switch (level) {
    FileBrowserLevel$Root() => title,
    FileBrowserLevel$Folder(:final name?) => name,
    FileBrowserLevel$Folder(:final root) ||
    FileBrowserLevel$Gallery(:final root) => rootOf(root).title,
  };
}

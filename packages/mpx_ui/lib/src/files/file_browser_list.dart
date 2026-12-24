import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/src/files/file_browser_controller.dart';
import 'package:mpx_ui/src/files/file_browser_glyph.dart';
import 'package:mpx_ui/src/files/file_browser_level.dart';
import 'package:mpx_ui/src/files/file_browser_policy.dart';
import 'package:mpx_ui/src/files/file_browser_recents.dart';
import 'package:mpx_ui/src/files/file_browser_search.dart';
import 'package:mpx_ui/src/files/file_browser_skin.dart';
import 'package:mpx_ui/src/files/file_browser_taps.dart';
import 'package:mpx_ui/src/files/file_folder_row.dart';
import 'package:mpx_ui/src/files/file_level_layer.dart';
import 'package:mpx_ui/src/files/file_notice.dart';
import 'package:mpx_ui/src/files/file_pick.dart';
import 'package:mpx_ui/src/files/file_placeholder_rows.dart';
import 'package:mpx_ui/src/files/file_row.dart';
import 'package:mpx_ui/src/files/file_scroll_view.dart';
import 'package:mpx_ui/src/files/file_section_slivers.dart';
import 'package:mpx_ui/src/files/file_tap_guard.dart';

/// Builds the gallery level of a file browser (a `FileGalleryLevel`). It
/// scrolls on a controller of its own, never on
/// [FileBrowserList.scrollController]: both levels are drawn while one gives
/// way to the other.
typedef FileBrowserLevelBuilder =
    Widget Function(BuildContext context, FileBrowserLevel$Gallery level);

/// Shows the host's menu for [file], whose row is at [row] on the screen. The
/// menu's "Select" calls [FileBrowserController.select].
typedef FileOfferSelect = void Function(IntakeFile file, Rect row);

/// A row of the host's under the roots of a file browser (scan a document).
@immutable
final class FileBrowserAction {
  /// Creates an action.
  const FileBrowserAction({
    required this.label,
    required this.glyph,
    required this.onTap,
    this.subtitle,
    this.disc,
  });

  /// The row's title.
  final String label;

  /// The line under it, where the policy's rows have one.
  final String? subtitle;

  /// The picture, drawn in the ambient [IconTheme].
  final Widget glyph;

  /// The disc behind the glyph, where the policy's rows have one; null for
  /// the folders'.
  final Color? disc;

  /// What a tap does. A burst of taps does it once.
  final VoidCallback onTap;
}

/// The list of a file browser: the roots, the host's [actions] and the
/// recent files, a folder's entries, or the results of a search, as the
/// [controller] has them, in the measures of its policy.
///
/// It draws both levels while one gives way to another, and starts each
/// level where it was scrolled to. The header and the search field are
/// widgets of their own, beside it.
///
/// ## Slots
///
/// - [gallery] builds the gallery level; an empty one without it.
/// - [thumbnailOf] gives a file's picture; a tile stands in without one.
/// - [notice] takes the place of the stock empty, no-results and no-access
///   states where it answers a widget.
/// - [onOfferSelect] shows the host's menu for a file held down; without
///   it such a file is selected at once.
///
/// A thumbnail needs an `AssetCacheProvider` above the list.
class FileBrowserList extends StatefulWidget {
  /// Creates the list of [controller].
  const FileBrowserList({
    required this.controller,
    required this.skin,
    this.scrollController,
    this.physics,
    this.padding = EdgeInsets.zero,
    this.actions = const [],
    this.gallery,
    this.thumbnailOf,
    this.notice,
    this.onOfferSelect,
    this.onOpenSettings,
    super.key,
  });

  /// The browser.
  final FileBrowserController controller;

  /// Colours, words, glyphs and press feedback.
  final FileBrowserSkin skin;

  /// Scrolls the shown list (a sheet's); null for one of the list's own.
  /// While a level change runs, the level that leaves is not on it.
  final ScrollController? scrollController;

  /// The physics, or null for the platform's.
  final ScrollPhysics? physics;

  /// What lies over the list: a header above, a search field or a panel
  /// below.
  final EdgeInsets padding;

  /// The host's rows, after the roots.
  final List<FileBrowserAction> actions;

  /// Builds the gallery level.
  final FileBrowserLevelBuilder? gallery;

  /// The picture of a file, or null for none.
  final MediaKey? Function(IntakeFile file)? thumbnailOf;

  /// Builds a state in place of files; null, or an answer of null, for the
  /// stock one.
  final Widget? Function(BuildContext context, FileBrowserNotice notice)?
  notice;

  /// Shows the menu of a file held down.
  final FileOfferSelect? onOfferSelect;

  /// Opens the system's settings, for a root whose access was refused.
  final VoidCallback? onOpenSettings;

  @override
  State<FileBrowserList> createState() => _FileBrowserListState();
}

/// A state a file browser shows in place of files.
@immutable
sealed class FileBrowserNotice {
  const FileBrowserNotice();

  /// No source has a recent file.
  const factory FileBrowserNotice.noFiles() = FileBrowserNotice$NoFiles;

  /// The folder is empty.
  const factory FileBrowserNotice.emptyFolder() = FileBrowserNotice$EmptyFolder;

  /// The search for [FileBrowserNotice$NoResults.query] found nothing.
  const factory FileBrowserNotice.noResults(String query) =
      FileBrowserNotice$NoResults;

  /// The root does not open.
  const factory FileBrowserNotice.noAccess(FileRootAccess access) =
      FileBrowserNotice$NoAccess;
}

/// [FileBrowserNotice.noFiles].
final class FileBrowserNotice$NoFiles extends FileBrowserNotice {
  /// Creates the notice.
  const FileBrowserNotice$NoFiles();
}

/// [FileBrowserNotice.emptyFolder].
final class FileBrowserNotice$EmptyFolder extends FileBrowserNotice {
  /// Creates the notice.
  const FileBrowserNotice$EmptyFolder();
}

/// [FileBrowserNotice.noResults].
final class FileBrowserNotice$NoResults extends FileBrowserNotice {
  /// Creates the notice.
  const FileBrowserNotice$NoResults(this.query);

  /// What was searched for.
  final String query;
}

/// [FileBrowserNotice.noAccess].
final class FileBrowserNotice$NoAccess extends FileBrowserNotice {
  /// Creates the notice.
  const FileBrowserNotice$NoAccess(this.access);

  /// Why.
  final FileRootAccess access;
}

class _FileBrowserListState extends State<FileBrowserList>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    value: 1,
  );
  final FileTapGuard _hostActions = FileTapGuard();

  FileBrowserController get _browser => widget.controller;

  @override
  void initState() {
    super.initState();
    _browser.change.addListener(_onChange);
  }

  @override
  void didUpdateWidget(FileBrowserList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    oldWidget.controller.change.removeListener(_onChange);
    _browser.change.addListener(_onChange);
    _motion.value = 1;
  }

  @override
  void dispose() {
    _browser.change.removeListener(_onChange);
    _motion.dispose();
    _hostActions.dispose();
    super.dispose();
  }

  void _onChange() {
    final change = _browser.change.value;
    if (change != null) {
      if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
        // The controller is still at it: the change ends once it is begun.
        scheduleMicrotask(() {
          if (mounted && identical(_browser.change.value, change)) {
            _browser.settleLevelChange();
          }
        });
        _motion.value = 1;
      } else {
        final transition = _browser.policy.levelTransition;
        _motion
          ..duration = change.forward
              ? transition.duration
              : transition.reverseDuration
          ..forward(from: 0);
      }
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final change = _browser.change.value;
    final shown = change?.to ?? _browser.level;
    return ColoredBox(
      color: widget.skin.tokens.background,
      child: ClipRect(
        child: IgnorePointer(
          ignoring: change != null,
          child: Stack(
            fit: StackFit.expand,
            children: switch (change) {
              null => [_layer(shown, FileLevelPart.alone, shown: true)],
              FileLevelChange(:final from, :final to, forward: true) => [
                _layer(from, FileLevelPart.under, shown: false),
                _layer(to, FileLevelPart.over, shown: true),
              ],
              // The level that leaves stays on top.
              FileLevelChange(:final from, :final to) => [
                _layer(to, FileLevelPart.under, shown: true),
                _layer(from, FileLevelPart.over, shown: false),
              ],
            },
          ),
        ),
      ),
    );
  }

  Widget _layer(
    FileBrowserLevel level,
    FileLevelPart part, {
    required bool shown,
  }) => FileLevelLayer(
    key: ObjectKey(level),
    transition: _browser.policy.levelTransition,
    part: part,
    motion: _motion,
    forward: _browser.change.value?.forward ?? true,
    background: widget.skin.tokens.background,
    child: ExcludeSemantics(
      excluding: !shown,
      child: switch (level) {
        final FileBrowserLevel$Gallery level =>
          widget.gallery?.call(context, level) ?? const SizedBox.expand(),
        _ => _FilesView(
          list: widget,
          level: level,
          shown: shown,
          hostActions: _hostActions,
        ),
      },
    ),
  );
}

/// A root or folder level, and over it what a search of it shows.
class _FilesView extends StatelessWidget {
  const _FilesView({
    required this.list,
    required this.level,
    required this.shown,
    required this.hostActions,
  });

  final FileBrowserList list;
  final FileBrowserLevel level;

  /// Whether the level is the shown one, not one that leaves.
  final bool shown;

  /// Guards what the host's own actions do.
  final FileTapGuard hostActions;

  FileBrowserController get _browser => list.controller;

  FileBrowserPolicy get _policy => _browser.policy;

  FileBrowserSkin get _skin => list.skin;

  // Rows before the end at which the next page is read.
  static const int _rowsAhead = 10;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _browser.search,
    builder: (context, search, _) => switch (search) {
      // Another query starts a list of its own, at its top.
      final FileSearchPhase$Results results when shown => _Appear(
        key: ValueKey(results.query),
        duration: _policy.header.searchFade,
        child: _scroll(
          slivers: _results(context, results),
          onNearEnd: _browser.loadMoreResults,
          ofLevel: false,
        ),
      ),
      _ => _level(context, search),
    },
  );

  Widget _level(BuildContext context, FileSearchPhase search) {
    final hidden =
        shown &&
        search is FileSearchPhase$Typing &&
        _policy.noQuery == FileNoQueryForm.hiddenList;
    final rows = switch (level) {
      FileBrowserLevel$Folder(:final phase) => ValueListenableBuilder(
        valueListenable: phase,
        builder: (context, phase, _) => _levelScroll(_folder(context, phase)),
      ),
      _ => ListenableBuilder(
        listenable: Listenable.merge([
          _browser.roots,
          _browser.recents,
          _browser.sort,
        ]),
        builder: (context, _) => _levelScroll(_root(context)),
      ),
    };
    return Semantics(
      container: hidden,
      button: hidden ? true : null,
      label: hidden ? _skin.labels.closeSearch : null,
      onTap: hidden ? _browser.closeSearch : null,
      child: GestureDetector(
        key: const ValueKey('mpx-file-search-cover'),
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: hidden ? _browser.closeSearch : null,
        child: IgnorePointer(
          ignoring: hidden,
          child: ExcludeSemantics(
            excluding: hidden,
            child: AnimatedOpacity(
              opacity: hidden ? 0 : 1,
              duration: _policy.header.searchFade,
              curve: Curves.easeInOut,
              child: rows,
            ),
          ),
        ),
      ),
    );
  }

  Widget _levelScroll(List<Widget> slivers) => _scroll(
    slivers: slivers,
    onNearEnd: () {
      if (shown) _browser.loadMore();
    },
    ofLevel: true,
  );

  Widget _scroll({
    required List<Widget> slivers,
    required VoidCallback onNearEnd,
    required bool ofLevel,
  }) => FileScrollView(
    controller: shown ? list.scrollController : null,
    physics: list.physics,
    initialOffset: ofLevel ? level.scrollOffset : 0,
    onOffset: ofLevel ? (offset) => level.scrollOffset = offset : null,
    nearEnd: _policy.row.height * _rowsAhead,
    onNearEnd: onNearEnd,
    dismissesKeyboard: true,
    slivers: [
      SliverPadding(padding: EdgeInsets.only(top: list.padding.top)),
      ...slivers,
      SliverPadding(
        padding: EdgeInsets.only(
          bottom: list.padding.bottom + _policy.section.gap,
        ),
      ),
    ],
  );

  // --- What each level shows ---

  List<Widget> _root(BuildContext context) {
    final sort = _browser.sort.value;
    final roots = _browser.roots.value;
    final labels = _skin.labels;
    return [
      if (roots != null && roots.length + list.actions.length > 0)
        _section(
          count: roots.length + list.actions.length,
          dividerStart: (_) => _policy.section.folderDividerStart,
          extentOf: (_) => _policy.folderRow.height,
          row: (context, index) => index < roots.length
              ? _rootRow(context, roots[index])
              : _actionRow(list.actions[index - roots.length]),
        ),
      ...switch (_browser.recents.value) {
        FileRecentsPhase$Loading() => [
          _placeholders(
            _policy.placeholder.rows,
            title: FileSectionTitle(
              labels.recentsHeader(_browser.recentsKind, sort),
              _policy.section.header,
            ),
          ),
        ],
        FileRecentsPhase$Ready(:final files, :final kind) => [
          _fileSection(
            files,
            subtitle: _policy.subtitle,
            title: FileSectionTitle(
              labels.recentsHeader(kind, sort),
              _policy.section.header,
            ),
          ),
        ],
        FileRecentsPhase$None() => [
          _notice(context, const FileBrowserNotice.noFiles()),
        ],
        FileRecentsPhase$Failed() => const [],
      },
    ];
  }

  List<Widget> _folder(BuildContext context, FileLevelPhase phase) =>
      switch (phase) {
        FileLevelPhase$Loading() => [_placeholders(_policy.placeholder.rows)],
        FileLevelPhase$Ready(:final entries) => [
          _section(
            count: entries.length,
            dividerStart: (index) => switch (entries[index]) {
              FileEntry$Folder() => _policy.section.folderDividerStart,
              FileEntry$File() => _policy.section.fileDividerStart,
            },
            extentOf: (index) => switch (entries[index]) {
              FileEntry$Folder() => _policy.folderRow.height,
              FileEntry$File() => _policy.row.height,
            },
            row: (context, index) => switch (entries[index]) {
              final FileEntry$Folder folder => _folderRow(context, folder),
              FileEntry$File(:final file) => _fileRow(file, _policy.subtitle),
            },
          ),
        ],
        FileLevelPhase$Empty() => [
          _notice(context, const FileBrowserNotice.emptyFolder()),
        ],
        FileLevelPhase$NoAccess(:final access) => [
          _notice(context, FileBrowserNotice.noAccess(access)),
        ],
        // The browser leaves such a level by itself.
        FileLevelPhase$Failed() => const [],
      };

  List<Widget> _results(BuildContext context, FileSearchPhase$Results results) {
    if (results.isNothing) {
      return [
        _notice(context, FileBrowserNotice.noResults(results.query.text)),
      ];
    }
    final FileSearchPhase$Results(:local, :localComplete, :remote) = results;
    final subtitle = _policy.searchSubtitle;
    return [
      if (local.isNotEmpty) _fileSection(local, subtitle: subtitle),
      ...switch (remote) {
        FileRemotePhase$Loading() => [
          _placeholders(_policy.placeholder.searchRows),
        ],
        FileRemotePhase$Ready(:final sections) => [
          for (final FileSearchSection(:header, :files) in sections)
            _fileSection(
              files,
              subtitle: subtitle,
              title: FileSectionTitle(
                header,
                _policy.section.resultsHeader,
                isResults: true,
              ),
            ),
        ],
        _ when local.isEmpty && !localComplete => [
          _placeholders(_policy.placeholder.searchRows),
        ],
        _ => const [],
      },
    ];
  }

  // --- Sections ---

  Widget _section({
    required int count,
    required Widget Function(BuildContext context, int index) row,
    required double Function(int index) extentOf,
    double? Function(int index)? dividerStart,
    FileSectionTitle? title,
  }) => FileSectionSliver(
    count: count,
    row: row,
    extentOf: extentOf,
    dividerStart: dividerStart,
    title: title,
    style: _policy.section,
    tokens: _skin.tokens,
  );

  Widget _fileSection(
    List<IntakeFile> files, {
    required FileSubtitleForm subtitle,
    FileSectionTitle? title,
  }) => _section(
    count: files.length,
    title: title,
    dividerStart: (_) => _policy.section.fileDividerStart,
    extentOf: (_) => _policy.row.height,
    row: (context, index) => _fileRow(files[index], subtitle),
  );

  Widget _placeholders(int count, {FileSectionTitle? title}) =>
      FilePlaceholderLight(
        sweep: _policy.placeholder.sweep,
        builder: (context, light) => _section(
          count: count,
          title: title,
          extentOf: (_) => _policy.placeholder.rowHeight,
          row: (context, index) {
            final row = FilePlaceholderRow(
              style: _policy.placeholder,
              tokens: _skin.tokens,
              light: light,
            );
            // Said once, not for each row.
            return index == 0
                ? Semantics(
                    container: true,
                    label: _skin.labels.loading,
                    child: row,
                  )
                : row;
          },
        ),
      );

  Widget _notice(BuildContext context, FileBrowserNotice notice) =>
      SliverFillRemaining(
        hasScrollBody: false,
        child: list.notice?.call(context, notice) ?? _stockNotice(notice),
      );

  Widget _stockNotice(FileBrowserNotice notice) {
    final labels = _skin.labels;
    final (glyph, text, action) = switch (notice) {
      FileBrowserNotice$NoFiles() => (
        FileBrowserGlyph.noFiles,
        labels.noFiles,
        null,
      ),
      FileBrowserNotice$EmptyFolder() => (
        FileBrowserGlyph.noFiles,
        labels.emptyFolder,
        null,
      ),
      FileBrowserNotice$NoResults(:final query) => (
        FileBrowserGlyph.search,
        labels.noResults(query),
        null,
      ),
      FileBrowserNotice$NoAccess(:final access) => (
        FileBrowserGlyph.noAccess,
        labels.noAccess(access),
        _accessAction(access),
      ),
    };
    return FileNotice(
      glyph: glyph,
      text: text,
      action: action,
      style: _policy.notice,
      skin: _skin,
    );
  }

  // Asking helps only a user who was not asked; after a refusal only the
  // system's settings do.
  (String, VoidCallback)? _accessAction(FileRootAccess access) =>
      switch ((access, _skin.labels.openSettings, list.onOpenSettings)) {
        (FileRootAccess.needsGrant, _, _) => (
          _skin.labels.allowAccess,
          () => unawaited(_browser.requestAccess()),
        ),
        (FileRootAccess.denied, final label?, final open?) => (
          label,
          () => hostActions.run(open),
        ),
        _ => null,
      };

  // --- Rows ---

  Widget _rootRow(BuildContext context, FileRoot root) => FileFolderRow(
    text: _skin.labels.rootOf(root),
    glyph: _glyph(switch (root.kind) {
      FileRootKind.deviceStorage => FileBrowserGlyph.deviceStorage,
      FileRootKind.removableStorage => FileBrowserGlyph.removableStorage,
      FileRootKind.appFolder => FileBrowserGlyph.folder,
      FileRootKind.gallery => FileBrowserGlyph.gallery,
      FileRootKind.systemFiles ||
      FileRootKind.host => FileBrowserGlyph.systemFiles,
    }),
    disc: _skin.tokens.discOf(root.kind),
    style: _policy.folderRow,
    skin: _skin,
    onTap: () => _browser.open(root),
  );

  Widget _actionRow(FileBrowserAction action) => FileFolderRow(
    text: FileBrowserText(action.label, action.subtitle),
    glyph: action.glyph,
    disc: action.disc ?? _skin.tokens.folderDisc,
    style: _policy.folderRow,
    skin: _skin,
    onTap: () => hostActions.run(action.onTap),
  );

  Widget _folderRow(BuildContext context, FileEntry$Folder folder) =>
      FileFolderRow(
        text: FileBrowserText(folder.name, _skin.labels.folder),
        glyph: _glyph(FileBrowserGlyph.folder),
        disc: _skin.tokens.folderDisc,
        style: _policy.folderRow,
        skin: _skin,
        onTap: () => _browser.enter(folder),
      );

  // Built under the row's own icon theme.
  Widget _glyph(FileBrowserGlyph glyph) =>
      Builder(builder: (context) => _skin.glyph(context, glyph));

  Widget _fileRow(IntakeFile file, FileSubtitleForm subtitle) {
    final pick = FilePick.file(file);
    return ListenableBuilder(
      // The row of another file starts anew, without this one's check.
      key: ValueKey(file.source),
      listenable: _browser.selection,
      builder: (context, _) => FileRow(
        name: file.name,
        subtitle: _skin.labels.subtitleOf(file, subtitle),
        thumbnail: list.thumbnailOf?.call(file),
        selected: _browser.isSelected(pick),
        enabled: _browser.filter.takes(pick),
        style: _policy.row,
        tokens: _skin.tokens.row,
        press: _skin.press,
        onTap: () => _browser.tap(file),
        onLongPress: () => _hold(context, file),
      ),
    );
  }

  void _hold(BuildContext context, IntakeFile file) {
    if (_browser.longPress(file) != FileBrowserOutcome.offerSelect) return;
    switch ((list.onOfferSelect, context.findRenderObject())) {
      case (final offer?, final RenderBox row):
        offer(file, row.localToGlobal(Offset.zero) & row.size);
      default:
        _browser.select(file);
    }
  }
}

/// Fades its child in as it appears.
class _Appear extends StatelessWidget {
  const _Appear({required this.duration, required this.child, super.key});

  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: duration,
    curve: Curves.easeInOut,
    builder: (context, opacity, child) =>
        Opacity(opacity: opacity, child: child),
    child: child,
  );
}

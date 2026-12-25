import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/src/files/file_browser_event.dart';
import 'package:mpx_ui/src/files/file_browser_level.dart';
import 'package:mpx_ui/src/files/file_browser_op.dart';
import 'package:mpx_ui/src/files/file_browser_policy.dart';
import 'package:mpx_ui/src/files/file_browser_recents.dart';
import 'package:mpx_ui/src/files/file_browser_search.dart';
import 'package:mpx_ui/src/files/file_browser_selection.dart';
import 'package:mpx_ui/src/files/file_browser_taps.dart';
import 'package:mpx_ui/src/files/file_level_reader.dart';
import 'package:mpx_ui/src/files/file_pick.dart';

/// The headless file browser: the stack of levels, the recent files, the
/// search, the sort, and what the user's actions lead to.
///
/// Every action is asked of [FileBrowserPolicy.outcomeOf] and answers the
/// outcome, already carried out; the one outcome left to the caller is
/// [FileBrowserOutcome.offerSelect], a menu whose "Select" calls [select].
/// What concerns the host comes to it as a [FileBrowserEvent].
///
/// Each part is a listenable of its own, so a header is not rebuilt with the
/// list:
///
/// | Listenable | Says |
/// | --- | --- |
/// | [levels], [change] | the stack, and the level change that runs |
/// | a folder level's `phase` | its entries, by page |
/// | [roots], [pickedElsewhere], [recents] | what the root level shows |
/// | [search], [query] | the search's phase, and the text typed |
/// | [sort], [selecting], [searchOffered], [canGoBack], [picking] | the values a header and a host's back need |
///
/// It reads the roots and the recent files as soon as it is made, and asks
/// the user for nothing until a root that needs a grant is opened. The
/// sources, the intake and the selection are the host's: [dispose] leaves
/// them alone.
final class FileBrowserController {
  /// Creates a browser at its root over [source].
  ///
  /// [recents] are the sources of recent files, the preferred first;
  /// [search] is the host's own search. [singleSelect] opens it for one
  /// file, delivered by the first tap. [filter] says which files may be
  /// picked, and [offersRoot] which of the source's roots are listed.
  FileBrowserController({
    required this.source,
    required this.intake,
    required this.selection,
    this.policy = FileBrowserPolicy.$Android,
    this.filter = const FileFilter.any(),
    this.singleSelect = false,
    this.offersRoot,
    this.pageSize = 60,
    this.onEvent,
    List<RecentFiles> recents = const [],
    FileSearchSource? search,
    FileSort sort = FileSort.date,
  }) : assert(pageSize > 0, 'A page holds at least one entry.'),
       recentsKind = recents.firstOrNull?.kind,
       _recents = FileRecentsReader(recents, pageSize: pageSize),
       _sort = ValueNotifier(sort),
       _selecting = ValueNotifier(!selection.isEmpty) {
    _search = FileSearchReader(
      scope: _searchScope,
      completeScope: _completeSearchScope,
      source: search,
      localDebounce: policy.localSearchDebounce,
      remoteDebounce: policy.remoteSearchDebounce,
    )..addListener(_refreshCanGoBack);
    _recents.addListener(_onListed);
    source.rootsChanged.addListener(_readRoots);
    selection.addListener(_onSelection);
    _refreshSearchOffered();
    _refreshPickedElsewhere();
    unawaited(_readRoots());
    unawaited(_recents.read(sort));
  }

  /// The files browsed.
  final FileSource source;

  /// Opens the system file picker.
  final FileIntake intake;

  /// What is picked. It lives through level changes and searches.
  final FileBrowserSelection selection;

  /// How the browser behaves.
  final FileBrowserPolicy policy;

  /// Which files may be picked.
  final FileFilter filter;

  /// Where the preferred source of recent files has them from, for a header
  /// shown before they are read; null without a source.
  final RecentFilesKind? recentsKind;

  /// Whether the browser was opened for one file.
  final bool singleSelect;

  /// Whether a root of [source] is on offer; null offers every one. For a
  /// host that has no place for one of them (the gallery without a media
  /// library behind it).
  final bool Function(FileRoot root)? offersRoot;

  /// Entries, and recent files, per page.
  final int pageSize;

  /// Hears what concerns the host.
  final ValueChanged<FileBrowserEvent>? onEvent;

  // A search reads the rest of a list in pages of this size: it shows
  // matches, not the entries, so nothing is gained by small ones.
  static const int _searchPage = 1000;

  final ValueNotifier<List<FileBrowserLevel>> _levels = ValueNotifier(
    List.unmodifiable([FileBrowserLevel.root()]),
  );
  final ValueNotifier<FileLevelChange?> _change = ValueNotifier(null);
  final ValueNotifier<List<FileRoot>?> _roots = ValueNotifier(null);
  final ValueNotifier<List<IntakeFile>> _pickedElsewhere = ValueNotifier(
    const [],
  );
  final ValueNotifier<String> _query = ValueNotifier('');
  final ValueNotifier<bool> _searchOffered = ValueNotifier(false);
  final ValueNotifier<bool> _canGoBack = ValueNotifier(false);
  final ValueNotifier<bool> _picking = ValueNotifier(false);
  final ValueNotifier<FileSort> _sort;
  final ValueNotifier<bool> _selecting;
  final FileRecentsReader _recents;
  late final FileSearchReader _search;

  final Map<FileBrowserLevel, FileLevelReader> _readers = {};
  // Covered levels whose entries are out of date; read again on return.
  final Set<FileBrowserLevel> _stale = {};
  Listenable? _tree;
  Timer? _changeEnd;
  int _rootsReading = 0;
  bool _selectMode = false;
  bool _delivered = false;
  bool _disposed = false;

  // --- Parts ---

  /// The stack, the root level first and the shown one last.
  ValueListenable<List<FileBrowserLevel>> get levels => _levels;

  /// The shown level.
  FileBrowserLevel get level => _levels.value.last;

  /// The level change that runs, or null.
  ValueListenable<FileLevelChange?> get change => _change;

  /// The roots on offer, by [offersRoot]; null until they are read.
  ValueListenable<List<FileRoot>?> get roots => _roots;

  /// The selected files that are not among the [recents] read so far, in the
  /// order they were picked: what the root would leave out of sight. Library
  /// items are not files here. Empty while the recent files load, and where
  /// the policy does not list them.
  ValueListenable<List<IntakeFile>> get pickedElsewhere => _pickedElsewhere;

  /// The recent files.
  ValueListenable<FileRecentsPhase> get recents => _recents;

  /// The search.
  ValueListenable<FileSearchPhase> get search => _search;

  /// The text in the search field, as typed; empty while the search is
  /// closed.
  ValueListenable<String> get query => _query;

  /// The order of files.
  ValueListenable<FileSort> get sort => _sort;

  /// Whether taps mark files: something is selected, or selecting was
  /// entered.
  ValueListenable<bool> get selecting => _selecting;

  /// Whether the shown level has a search button, by the policy's rule. It
  /// does not say whether the search is open.
  ValueListenable<bool> get searchOffered => _searchOffered;

  /// Whether [back] has something to undo here; false when it is the host's.
  ValueListenable<bool> get canGoBack => _canGoBack;

  /// Whether the system file picker is open.
  ValueListenable<bool> get picking => _picking;

  /// Where the browser stands, as the policy is asked about it.
  FileBrowserState get state => FileBrowserState(
    atRoot: level.isRoot,
    searchOpen: _search.value.isOpen,
    hasSelection: !selection.isEmpty,
    selectMode: _selectMode,
    singleSelect: singleSelect,
    transitioning: _change.value != null,
    delivered: _delivered,
  );

  // --- Levels ---

  /// A tap on [root]: enters it, or opens the system file picker, by its
  /// reach.
  FileBrowserOutcome open(FileRoot root) {
    if (!level.isRoot) return FileBrowserOutcome.nothing;
    final outcome = policy.outcomeOf(switch (root.reach) {
      FileReach$Walked() => const FileBrowserTrigger.folderTap(),
      FileReach$MediaLibrary() => const FileBrowserTrigger.galleryRootTap(),
      FileReach$SystemPicker() => const FileBrowserTrigger.systemRootTap(),
    }, state);
    switch (outcome) {
      case FileBrowserOutcome.enterLevel:
        _watch(root.id);
        _enterFolder(root, FolderPath.top, root.name);
      case FileBrowserOutcome.enterGallery:
        _go([..._levels.value, FileBrowserLevel.gallery(root)], forward: true);
      case FileBrowserOutcome.openSystemPicker:
        unawaited(pickFromSystem(root));
      case FileBrowserOutcome.nothing ||
          FileBrowserOutcome.toggle ||
          FileBrowserOutcome.deliver ||
          FileBrowserOutcome.offerSelect ||
          FileBrowserOutcome.startSelecting ||
          FileBrowserOutcome.stopSelecting ||
          FileBrowserOutcome.join ||
          FileBrowserOutcome.refuse ||
          FileBrowserOutcome.closeSearch ||
          FileBrowserOutcome.leaveLevel ||
          FileBrowserOutcome.hostBack:
        break;
    }
    return outcome;
  }

  /// A tap on [folder] of the shown level: enters it.
  FileBrowserOutcome enter(FileEntry$Folder folder) {
    if (level case FileBrowserLevel$Folder(:final root)) {
      final outcome = policy.outcomeOf(
        const FileBrowserTrigger.folderTap(),
        state,
      );
      if (outcome == FileBrowserOutcome.enterLevel) {
        _enterFolder(root, folder.path, folder.name);
      }
      return outcome;
    }
    return FileBrowserOutcome.nothing;
  }

  /// Goes back: closes the search, else leaves the level. False when there
  /// is nothing to undo and back is the host's.
  bool back() {
    switch (policy.outcomeOf(const FileBrowserTrigger.back(), state)) {
      case FileBrowserOutcome.hostBack:
        return false;
      case FileBrowserOutcome.closeSearch:
        closeSearch();
      case FileBrowserOutcome.leaveLevel:
        _backTo(_levels.value.length - 1);
      case FileBrowserOutcome.nothing ||
          FileBrowserOutcome.toggle ||
          FileBrowserOutcome.deliver ||
          FileBrowserOutcome.offerSelect ||
          FileBrowserOutcome.startSelecting ||
          FileBrowserOutcome.stopSelecting ||
          FileBrowserOutcome.enterLevel ||
          FileBrowserOutcome.enterGallery ||
          FileBrowserOutcome.openSystemPicker ||
          FileBrowserOutcome.join ||
          FileBrowserOutcome.refuse:
        break;
    }
    return true;
  }

  /// Ends the running level change now. It ends by itself after the
  /// policy's time; a skin that draws no motion calls this at once.
  void settleLevelChange() {
    if (_change.value == null) return;
    _changeEnd?.cancel();
    _change.value = null;
    _leaveIfLost();
  }

  /// Reads the next page of what the shown level lists: a folder's entries,
  /// or the recent files at the root. For a list near its end; calling it
  /// often asks once.
  void loadMore() => _loadMore();

  /// Asks the user again for the shown level's root.
  Future<void> requestAccess() async {
    // While the answer is awaited the level loads, so a burst asks once.
    if (_readers[level]
        case final FileLevelReader reader &&
            FileLevelReader(value: FileLevelPhase$NoAccess())) {
      await reader.read(_sort.value, ask: true);
    }
  }

  /// Reads the roots, the recent files and the shown level again; what they
  /// show stays until the answers land. For a host whose files may have
  /// changed unseen (the app was resumed).
  void refresh() {
    unawaited(_readRoots());
    unawaited(_recents.read(_sort.value));
    _readLevels();
  }

  /// Switches the sort; nothing where the policy offers none, or during a
  /// level change. Of a burst the last one counts: an older reading is
  /// dropped.
  void toggleSort() {
    if (!policy.offersSort || _change.value != null) return;
    _sort.value = switch (_sort.value) {
      FileSort.date => FileSort.name,
      FileSort.name => FileSort.date,
    };
    unawaited(_recents.read(_sort.value));
    _readLevels();
  }

  // --- Search ---

  /// Opens the search over the shown level. The host's source takes part at
  /// the root only. Nothing on the gallery level, or during a level change.
  void openSearch() {
    if (_change.value != null) return;
    switch (level) {
      case FileBrowserLevel$Root():
        _search.open(asksSource: true);
      case FileBrowserLevel$Folder():
        _search.open(asksSource: false);
      case FileBrowserLevel$Gallery():
        break;
    }
  }

  /// The search field holds [text] now; nothing while the search is closed.
  void typeQuery(String text) {
    if (!_search.value.isOpen) return;
    _query.value = text;
    _search.type(text);
  }

  /// Asks the host's search source for its next page. For a list near its
  /// end; calling it often asks once.
  void loadMoreResults() => unawaited(_search.loadMore());

  /// Closes the search; the level shows again. The selection stays.
  void closeSearch() {
    _query.value = '';
    _search.close();
  }

  // --- Picks ---

  /// Whether [pick] is selected.
  bool isSelected(FilePick pick) => selection.contains(pick);

  /// Why picking [pick] would be refused now, or null: the [filter] first,
  /// then the selection's own reasons. Null for a selected one.
  FileRefusal? refusalOf(FilePick pick) => switch (pick) {
    _ when selection.contains(pick) => null,
    _ when !filter.takes(pick) => const FileRefusal.filtered(),
    _ => selection.refusalOf(pick),
  };

  /// A tap on [file], in a level or among search results.
  FileBrowserOutcome tap(IntakeFile file) => _act(
    FilePick.file(file),
    ({required selected, required refused}) =>
        FileBrowserTrigger.fileTap(selected: selected, refused: refused),
  );

  /// A long press on [file]. On [FileBrowserOutcome.offerSelect] the caller
  /// shows a menu whose "Select" calls [select].
  FileBrowserOutcome longPress(IntakeFile file) => _act(
    FilePick.file(file),
    ({required selected, required refused}) =>
        FileBrowserTrigger.fileLongPress(selected: selected, refused: refused),
  );

  /// "Select" was chosen for [file]: enters selecting with it selected.
  FileBrowserOutcome select(IntakeFile file) => _act(
    FilePick.file(file),
    ({required selected, required refused}) =>
        FileBrowserTrigger.selectChosen(selected: selected, refused: refused),
  );

  /// A tap on a cell of the gallery level, on its picture or its check.
  FileBrowserOutcome tapAsset(LibraryAsset asset) => _act(
    FilePick.asset(asset),
    ({required selected, required refused}) =>
        FileBrowserTrigger.galleryCellTap(selected: selected, refused: refused),
  );

  /// Opens the system file picker for [root]; what it returns joins the
  /// selection or is delivered, by the policy. Nothing while one is open.
  Future<void> pickFromSystem(FileRoot root) async {
    if (_picking.value) return;
    final outcome = policy.outcomeOf(
      const FileBrowserTrigger.systemRootTap(),
      state,
    );
    if (outcome != FileBrowserOutcome.openSystemPicker) return;
    _picking.value = true;
    List<IntakeFile>? files;
    try {
      files = await intake.pickFiles(
        filter: filter.intake,
        multiple: !singleSelect,
      );
    } on Object catch (error, stackTrace) {
      FileBrowserOp.reportSystemPickFailure(error, stackTrace);
    }
    if (_disposed) return;
    _picking.value = false;
    if (files == null) {
      _tell(FileBrowserEvent.systemPickFailed(root));
    } else {
      _takeSystemPick(files);
    }
  }

  /// The user goes on picking after a deliver: taps act again, and the next
  /// deliver is told.
  ///
  /// A browser delivers once and then ignores taps, so that a burst of them
  /// finishes the host once. A host that could not finish with what
  /// [FileBrowserEvent.delivered] gave it, and leaves the browser open, calls
  /// this, also from the event itself; without it nothing can be picked any
  /// more. Not for a host that is finishing: a second tap would deliver
  /// again. Nothing when nothing was delivered.
  void resumePicking() => _delivered = false;

  /// Stops listening and drops every answer still to come.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _changeEnd?.cancel();
    _tree?.removeListener(_onTreeChanged);
    source.rootsChanged.removeListener(_readRoots);
    selection.removeListener(_onSelection);
    for (final reader in _readers.values) {
      reader
        ..close()
        ..dispose();
    }
    _recents
      ..close()
      ..dispose();
    _search.dispose();
    for (final part in [
      _levels,
      _change,
      _roots,
      _pickedElsewhere,
      _query,
      _sort,
      _selecting,
      _searchOffered,
      _canGoBack,
      _picking,
    ]) {
      part.dispose();
    }
  }

  // --- Levels, inside ---

  void _enterFolder(FileRoot root, FolderPath path, String? name) {
    final reader = FileLevelReader(
      source: source,
      root: root.id,
      path: path,
      pageSize: pageSize,
    );
    final level = FileBrowserLevel.folder(
      root: root,
      path: path,
      name: name,
      phase: reader,
    );
    _readers[level] = reader..addListener(_onLevelPhase);
    _go([..._levels.value, level], forward: true);
    // The root itself is what the user opened: only there it asks.
    unawaited(reader.read(_sort.value, ask: path == FolderPath.top));
  }

  // Leaves every level from the one at [depth] on.
  void _backTo(int depth) {
    final levels = _levels.value;
    for (final left in levels.skip(depth)) {
      _stale.remove(left);
      _readers.remove(left)
        ?..removeListener(_onLevelPhase)
        ..close();
    }
    _go(levels.sublist(0, depth), forward: false);
    if (level.isRoot) _unwatch();
    if (_stale.remove(level)) _read(level);
  }

  void _go(List<FileBrowserLevel> levels, {required bool forward}) {
    closeSearch();
    _change.value = FileLevelChange(
      from: level,
      to: levels.last,
      forward: forward,
    );
    _levels.value = List.unmodifiable(levels);
    _refreshCanGoBack();
    _refreshSearchOffered();
    _changeEnd = Timer(
      forward ? policy.enterDuration : policy.leaveDuration,
      settleLevelChange,
    );
  }

  // Goes back from a shown level that could not be listed; held while a
  // level change runs, and asked again when it ends.
  void _leaveIfLost() {
    if (_change.value != null) return;
    if (level
        case final FileBrowserLevel$Folder lost &&
            FileBrowserLevel$Folder(
              phase: ValueListenable(
                value: FileLevelPhase$Failed(:final failure),
              ),
            )) {
      _backTo(switch (failure) {
        FileRootUnavailable() => 1,
        FileLevelUnreadable() => _levels.value.length - 1,
      });
      _tell(FileBrowserEvent.levelLost(lost, failure));
    }
  }

  void _onLevelPhase() {
    _onListed();
    _leaveIfLost();
  }

  // The shown level now, the covered ones when they show again.
  void _readLevels() {
    _stale.addAll(_readers.keys);
    if (_stale.remove(level)) _read(level);
  }

  void _read(FileBrowserLevel level) {
    if (_readers[level] case final reader?) {
      unawaited(reader.read(_sort.value));
    }
  }

  void _loadMore({int? limit}) {
    if (level.isRoot) {
      unawaited(_recents.loadMore(limit: limit));
    } else if (_readers[level] case final reader?) {
      unawaited(reader.loadMore(limit: limit));
    }
  }

  Future<void> _readRoots() async {
    final reading = ++_rootsReading;
    List<FileRoot> roots;
    try {
      roots = await source.roots();
    } on Object catch (error, stackTrace) {
      // Outside the source's contract.
      FilesOp.reportRootsFailure(
        'threw.${error.runtimeType}',
        error: error,
        stackTrace: stackTrace,
      );
      roots = const [];
    }
    if (_disposed || reading != _rootsReading) return;
    _roots.value = switch (offersRoot) {
      null => roots,
      final offers => [...roots.where(offers)],
    };
  }

  void _watch(FileRootId root) {
    _unwatch();
    _tree = source.changesOf(root)..addListener(_onTreeChanged);
  }

  void _unwatch() {
    _tree?.removeListener(_onTreeChanged);
    _tree = null;
  }

  void _onTreeChanged() {
    // The answer to our own question: the reading goes on by itself.
    if (_readers.values.any((reader) => reader.isAsking)) return;
    _readLevels();
  }

  // --- Values derived from the shown list ---

  void _onListed() {
    _refreshSearchOffered();
    _refreshPickedElsewhere();
    _search.refresh();
  }

  void _refreshCanGoBack() =>
      _canGoBack.value = _search.value.isOpen || !level.isRoot;

  // The files the shown level has, for whoever counts or searches them.
  _ShownFiles _shownFiles() => switch (level) {
    FileBrowserLevel$Root() => switch (_recents.value) {
      FileRecentsPhase$Loading() => _ShownFiles.loading,
      FileRecentsPhase$Ready(:final files, :final kind, :final hasMore) =>
        _ShownFiles(
          files,
          count: files.length,
          // Files sent before are the host's to search in full.
          complete: !hasMore || kind == RecentFilesKind.sent,
        ),
      FileRecentsPhase$None() ||
      FileRecentsPhase$Failed() => _ShownFiles.nothing,
    },
    FileBrowserLevel$Folder(:final phase) => switch (phase.value) {
      FileLevelPhase$Loading() => _ShownFiles.loading,
      FileLevelPhase$Ready(:final entries, :final total, :final hasMore) =>
        _ShownFiles.of(entries, total: total, complete: !hasMore),
      FileLevelPhase$Empty() ||
      FileLevelPhase$Failed() ||
      FileLevelPhase$NoAccess() => _ShownFiles.nothing,
    },
    FileBrowserLevel$Gallery() => _ShownFiles.nothing,
  };

  void _refreshSearchOffered() {
    final shown = _shownFiles();
    _searchOffered.value = switch (level) {
      FileBrowserLevel$Gallery() => false,
      FileBrowserLevel$Root() ||
      FileBrowserLevel$Folder() => policy.searchButton.shows(
        atRoot: level.isRoot,
        files: shown.count,
        loading: shown.isLoading,
        selecting: state.isSelecting,
      ),
    };
  }

  FileSearchScope _searchScope() => switch (_shownFiles()) {
    _ShownFiles(:final files, :final complete) => (
      files: files,
      complete: complete,
    ),
  };

  void _refreshPickedElsewhere() {
    final files = policy.listsPickedElsewhere
        ? _notAmong(_recents.value)
        : const <IntakeFile>[];
    if (listEquals(files, _pickedElsewhere.value)) return;
    _pickedElsewhere.value = files;
  }

  List<IntakeFile> _notAmong(FileRecentsPhase recents) {
    final Set<FilePick> listed;
    switch (recents) {
      // Which of them it will list is not known yet.
      case FileRecentsPhase$Loading():
        return const [];
      case FileRecentsPhase$Ready(:final files):
        listed = files.map(FilePick.file).toSet();
      case FileRecentsPhase$None() || FileRecentsPhase$Failed():
        listed = const {};
    }
    return List.unmodifiable([
      for (final pick in selection.picks)
        if (pick case FilePick$File(:final file) when !listed.contains(pick))
          file,
    ]);
  }

  void _completeSearchScope() => _loadMore(limit: _searchPage);

  // --- Picks, inside ---

  FileBrowserOutcome _act(
    FilePick pick,
    FileBrowserTrigger Function({required bool selected, required bool refused})
    trigger,
  ) {
    final refusal = refusalOf(pick);
    final selected = selection.contains(pick);
    final outcome = policy.outcomeOf(
      trigger(selected: selected, refused: refusal != null),
      state,
    );
    switch (outcome) {
      case FileBrowserOutcome.toggle:
        if (!_toggle(pick)) return FileBrowserOutcome.refuse;
      case FileBrowserOutcome.startSelecting:
        _selectMode = true;
        if (!selected && !_toggle(pick)) {
          _selectMode = false;
          return FileBrowserOutcome.refuse;
        }
        _onSelection();
      case FileBrowserOutcome.deliver:
        _deliver([pick]);
      case FileBrowserOutcome.refuse:
        if (refusal case final reason?) {
          _tell(FileBrowserEvent.refused(pick, reason));
        }
      case FileBrowserOutcome.nothing ||
          FileBrowserOutcome.offerSelect ||
          FileBrowserOutcome.stopSelecting ||
          FileBrowserOutcome.enterLevel ||
          FileBrowserOutcome.enterGallery ||
          FileBrowserOutcome.openSystemPicker ||
          FileBrowserOutcome.join ||
          FileBrowserOutcome.closeSearch ||
          FileBrowserOutcome.leaveLevel ||
          FileBrowserOutcome.hostBack:
        break;
    }
    return outcome;
  }

  // False when the selection refused after all; the host is told.
  bool _toggle(FilePick pick) {
    switch (selection.toggle(pick)) {
      case FileToggle$Selected() || FileToggle$Deselected():
        return true;
      case FileToggle$Refused(:final reason):
        _tell(FileBrowserEvent.refused(pick, reason));
        return false;
    }
  }

  void _deliver(List<FilePick> picks) {
    _delivered = true;
    _tell(FileBrowserEvent.delivered(List.unmodifiable(picks)));
  }

  void _takeSystemPick(List<IntakeFile> files) {
    final outcome = files.isEmpty
        ? FileBrowserOutcome.nothing
        : policy.outcomeOf(
            const FileBrowserTrigger.systemPickReturned(),
            state,
          );
    final taken = <FilePick>[];
    var refused = 0;
    if (outcome != FileBrowserOutcome.nothing) {
      for (final pick in files.map(FilePick.file).toSet()) {
        if (refusalOf(pick) case final reason?) {
          refused++;
          _tell(FileBrowserEvent.refused(pick, reason));
        } else if (outcome == FileBrowserOutcome.deliver ||
            // One that is selected already stays so.
            selection.contains(pick) ||
            _toggle(pick)) {
          taken.add(pick);
        } else {
          refused++;
        }
      }
    }
    FileBrowserOp.reportSystemPick(taken: taken.length, refused: refused);
    if (outcome == FileBrowserOutcome.deliver && taken.isNotEmpty) {
      _deliver(taken);
    }
  }

  void _onSelection() {
    _refreshPickedElsewhere();
    if (selection.isEmpty) {
      final outcome = policy.outcomeOf(
        const FileBrowserTrigger.selectionEmptied(),
        state,
      );
      if (outcome == FileBrowserOutcome.stopSelecting) _selectMode = false;
    }
    final selecting = state.isSelecting;
    if (selecting == _selecting.value) return;
    _selecting.value = selecting;
    _refreshSearchOffered();
    _tell(FileBrowserEvent.selectingChanged(selecting: selecting));
  }

  void _tell(FileBrowserEvent event) => onEvent?.call(event);
}

/// The files of the shown level: the recent ones at the root, a folder's own
/// in it.
final class _ShownFiles {
  const _ShownFiles(
    this.files, {
    required this.count,
    required this.complete,
    this.isLoading = false,
  });

  /// The files among a folder's [entries], of which there are [total].
  factory _ShownFiles.of(
    List<FileEntry> entries, {
    required int total,
    required bool complete,
  }) {
    final files = [
      for (final entry in entries)
        if (entry case FileEntry$File(:final file)) file,
    ];
    return _ShownFiles(
      files,
      // Folders come first: what is not read yet counts as files.
      count: total - (entries.length - files.length),
      complete: complete,
    );
  }

  static const _ShownFiles nothing = _ShownFiles([], count: 0, complete: true);

  static const _ShownFiles loading = _ShownFiles(
    [],
    count: 0,
    complete: false,
    isLoading: true,
  );

  /// The files read so far.
  final List<IntakeFile> files;

  /// How many there are, the ones not read yet too.
  final int count;

  /// Whether they are being read for the first time.
  final bool isLoading;

  /// Whether [files] are all a search has to look at.
  final bool complete;
}

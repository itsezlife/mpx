import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_ui/mpx_ui.dart';

const _nothing = FileBrowserOutcome.nothing;
const _toggle = FileBrowserOutcome.toggle;
const _deliver = FileBrowserOutcome.deliver;
const _refuse = FileBrowserOutcome.refuse;
const _enter = FileBrowserOutcome.enterLevel;

// The states a row of the table starts from.
const _root = FileBrowserState();
const _folder = FileBrowserState(atRoot: false);
const _picked = FileBrowserState(hasSelection: true);
const _selecting = FileBrowserState(selectMode: true, hasSelection: true);
const _emptied = FileBrowserState(selectMode: true);
const _search = FileBrowserState(searchOpen: true);
const _searchPicked = FileBrowserState(searchOpen: true, hasSelection: true);
const _single = FileBrowserState(singleSelect: true);
const _singleSearch = FileBrowserState(singleSelect: true, searchOpen: true);
const _moving = FileBrowserState(atRoot: false, transitioning: true);
const _delivered = FileBrowserState(delivered: true);

const _tap = FileBrowserTrigger.fileTap();
const _tapSelected = FileBrowserTrigger.fileTap(selected: true);
const _tapRefused = FileBrowserTrigger.fileTap(refused: true);
const _hold = FileBrowserTrigger.fileLongPress();
const _holdSelected = FileBrowserTrigger.fileLongPress(selected: true);
const _holdRefused = FileBrowserTrigger.fileLongPress(refused: true);
const _select = FileBrowserTrigger.selectChosen();
const _selectRefused = FileBrowserTrigger.selectChosen(refused: true);
const _lastOff = FileBrowserTrigger.selectionEmptied();
const _folderTap = FileBrowserTrigger.folderTap();
const _systemRoot = FileBrowserTrigger.systemRootTap();
const _galleryRoot = FileBrowserTrigger.galleryRootTap();
const _cell = FileBrowserTrigger.galleryCellTap();
const _cellSelected = FileBrowserTrigger.galleryCellTap(selected: true);
const _cellRefused = FileBrowserTrigger.galleryCellTap(refused: true);
const _systemPick = FileBrowserTrigger.systemPickReturned();
const _back = FileBrowserTrigger.back();

/// Every tap, for the rows that say "any tap".
const _taps = [
  _tap,
  _tapSelected,
  _tapRefused,
  _hold,
  _holdSelected,
  _holdRefused,
  _select,
  _selectRefused,
  _folderTap,
  _systemRoot,
  _galleryRoot,
  _cell,
  _cellSelected,
  _cellRefused,
];

typedef _Row = (
  String,
  FileBrowserState,
  FileBrowserTrigger,
  FileBrowserOutcome android,
  FileBrowserOutcome ios,
);

final List<_Row> _table = [
  // Nothing selected.
  ('root, tap a file', _root, _tap, _toggle, _deliver),
  ('folder, tap a file', _folder, _tap, _toggle, _deliver),
  ('root, hold a file', _root, _hold, _toggle, FileBrowserOutcome.offerSelect),
  (
    'folder, hold a file',
    _folder,
    _hold,
    _toggle,
    FileBrowserOutcome.offerSelect,
  ),
  (
    'Select chosen',
    _root,
    _select,
    FileBrowserOutcome.startSelecting,
    FileBrowserOutcome.startSelecting,
  ),
  // Selecting, or any selection.
  ('selecting, tap a file', _selecting, _tap, _toggle, _toggle),
  (
    'selecting, tap a selected file',
    _selecting,
    _tapSelected,
    _toggle,
    _toggle,
  ),
  ('selecting, hold a file', _selecting, _hold, _toggle, _toggle),
  ('a selection, tap a file', _picked, _tap, _toggle, _toggle),
  ('a selection, tap a selected file', _picked, _tapSelected, _toggle, _toggle),
  (
    'a selection, hold a selected file',
    _picked,
    _holdSelected,
    _toggle,
    _toggle,
  ),
  ('selecting, none left on yet, tap', _emptied, _tap, _toggle, _toggle),
  (
    'selecting, the last file off',
    _emptied,
    _lastOff,
    FileBrowserOutcome.stopSelecting,
    FileBrowserOutcome.stopSelecting,
  ),
  ('a selection, the last file off', _root, _lastOff, _nothing, _nothing),
  // Folders and rows that start something.
  for (final (name, state) in const [
    ('root', _root),
    ('folder', _folder),
    ('selecting', _selecting),
    ('single', _single),
  ]) ...[
    ('$name, tap a folder', state, _folderTap, _enter, _enter),
    (
      '$name, tap a system picker root',
      state,
      _systemRoot,
      FileBrowserOutcome.openSystemPicker,
      FileBrowserOutcome.openSystemPicker,
    ),
    (
      '$name, tap the gallery root',
      state,
      _galleryRoot,
      FileBrowserOutcome.enterGallery,
      FileBrowserOutcome.enterGallery,
    ),
  ],
  (
    'a system pick returns',
    _root,
    _systemPick,
    FileBrowserOutcome.join,
    FileBrowserOutcome.join,
  ),
  (
    'selecting, a system pick returns',
    _selecting,
    _systemPick,
    FileBrowserOutcome.join,
    FileBrowserOutcome.join,
  ),
  // The gallery level.
  ('gallery, tap a cell', _folder, _cell, _toggle, _toggle),
  ('gallery, tap a selected cell', _picked, _cellSelected, _toggle, _toggle),
  // Search results, local and remote alike.
  ('search, tap a file', _search, _tap, _toggle, _deliver),
  (
    'search with a selection, tap a file',
    _searchPicked,
    _tap,
    _toggle,
    _toggle,
  ),
  // Single select.
  ('single, tap a file', _single, _tap, _deliver, _deliver),
  ('single, tap a search result', _singleSearch, _tap, _deliver, _deliver),
  ('single, tap a cell', _single, _cell, _deliver, _deliver),
  ('single, hold a file', _single, _hold, _deliver, _nothing),
  ('single, a system pick returns', _single, _systemPick, _deliver, _deliver),
  // Refused files.
  for (final (name, state) in const [
    ('root', _root),
    ('folder', _folder),
    ('selecting', _selecting),
    ('search', _search),
    ('single', _single),
  ]) ...[
    ('$name, tap a refused file', state, _tapRefused, _refuse, _refuse),
    ('$name, tap a refused cell', state, _cellRefused, _refuse, _refuse),
  ],
  ('root, hold a refused file', _root, _holdRefused, _refuse, _refuse),
  ('Select chosen on a refused file', _root, _selectRefused, _refuse, _refuse),
  (
    'a selected file is let go even where the limits refuse more',
    _selecting,
    const FileBrowserTrigger.fileTap(selected: true, refused: true),
    _toggle,
    _toggle,
  ),
  // Guards.
  for (final (index, trigger) in _taps.indexed) ...[
    ('a level change runs, tap $index', _moving, trigger, _nothing, _nothing),
    ('delivered already, tap $index', _delivered, trigger, _nothing, _nothing),
  ],
  ('a level change runs, back', _moving, _back, _nothing, _nothing),
  (
    'a level change runs, a system pick returns',
    _moving,
    _systemPick,
    FileBrowserOutcome.join,
    FileBrowserOutcome.join,
  ),
  (
    'delivered already, a system pick',
    _delivered,
    _systemPick,
    _nothing,
    _nothing,
  ),
  // Back.
  (
    'search open, back',
    _search,
    _back,
    FileBrowserOutcome.closeSearch,
    FileBrowserOutcome.closeSearch,
  ),
  (
    'search open in a folder, back',
    const FileBrowserState(atRoot: false, searchOpen: true),
    _back,
    FileBrowserOutcome.closeSearch,
    FileBrowserOutcome.closeSearch,
  ),
  (
    'folder, back',
    _folder,
    _back,
    FileBrowserOutcome.leaveLevel,
    FileBrowserOutcome.leaveLevel,
  ),
  (
    'root, back',
    _root,
    _back,
    FileBrowserOutcome.hostBack,
    FileBrowserOutcome.hostBack,
  ),
  (
    'selecting at the root, back',
    _selecting,
    _back,
    FileBrowserOutcome.hostBack,
    FileBrowserOutcome.hostBack,
  ),
];

void main() {
  test(r'the tap table, $Android', () {
    for (final (name, state, trigger, outcome, _) in _table) {
      expect(
        FileBrowserPolicy.$Android.outcomeOf(trigger, state),
        outcome,
        reason: name,
      );
    }
  });

  test(r'the tap table, $IOS', () {
    for (final (name, state, trigger, _, outcome) in _table) {
      expect(
        FileBrowserPolicy.$IOS.outcomeOf(trigger, state),
        outcome,
        reason: name,
      );
    }
  });

  test('a host that delivers a system pick', () {
    for (final preset in [FileBrowserPolicy.$Android, FileBrowserPolicy.$IOS]) {
      final policy = preset.copyWith(systemPick: SystemPickResult.deliver);
      for (final (name, state, outcome) in const [
        ('nothing selected', _root, _deliver),
        ('a selection', _picked, _deliver),
        ('selecting', _selecting, _deliver),
        ('single', _single, _deliver),
        ('a level change runs', _moving, _deliver),
        ('delivered already', _delivered, _nothing),
      ]) {
        expect(policy.outcomeOf(_systemPick, state), outcome, reason: name);
      }
      // The rest of the preset's table stands.
      expect(policy.outcomeOf(_tap, _root), preset.outcomeOf(_tap, _root));
    }
  });

  test('a burst of taps after a deliver delivers once', () {
    var state = _root;
    var delivers = 0;
    for (var i = 0; i < 5; i++) {
      if (FileBrowserPolicy.$IOS.outcomeOf(_tap, state) == _deliver) {
        delivers++;
        state = _delivered;
      }
    }
    expect(delivers, 1);
  });

  test('when the search button shows', () {
    for (final (name, atRoot, files, loading, selecting, android, ios)
        in const [
          ('an empty root', true, 0, false, false, true, false),
          ('a root still loading', true, 0, true, false, true, true),
          ('a root with ten files', true, 10, false, false, true, false),
          ('a root with eleven', true, 11, false, false, true, true),
          ('eleven, selecting', true, 11, false, true, true, false),
          ('loading, selecting', true, 0, true, true, true, false),
          ('an empty folder', false, 0, false, false, false, false),
          ('a folder with a file', false, 1, false, false, true, false),
          ('a folder with eleven', false, 11, false, false, true, true),
        ]) {
      for (final (policy, shows) in [
        (FileBrowserPolicy.$Android, android),
        (FileBrowserPolicy.$IOS, ios),
      ]) {
        expect(
          policy.searchButton.shows(
            atRoot: atRoot,
            files: files,
            loading: loading,
            selecting: selecting,
          ),
          shows,
          reason: name,
        );
      }
    }
  });

  test('the presets\' values', () {
    const android = FileBrowserPolicy.$Android;
    expect(android.searchPlacement, FileSearchPlacement.header);
    expect(android.localSearchDebounce, const Duration(milliseconds: 300));
    expect(android.remoteSearchDebounce, const Duration(milliseconds: 350));
    expect(android.offersSort, isTrue);
    expect(android.subtitle, FileSubtitleForm.size);
    expect(android.noQuery, FileNoQueryForm.level);
    expect(android.enterDuration, const Duration(milliseconds: 220));
    expect(android.leaveDuration, const Duration(milliseconds: 200));

    const ios = FileBrowserPolicy.$IOS;
    expect(ios.searchPlacement, FileSearchPlacement.bottom);
    expect(ios.remoteSearchDebounce, const Duration(milliseconds: 600));
    expect(ios.offersSort, isFalse);
    expect(ios.subtitle, FileSubtitleForm.sizeAndDate);
    expect(ios.searchSubtitle, FileSubtitleForm.size);
    expect(ios.noQuery, FileNoQueryForm.hiddenList);
    expect(ios.enterDuration, const Duration(milliseconds: 500));
    expect(ios.leaveDuration, const Duration(milliseconds: 500));
  });

  group('the style', () {
    test("has its presets' values", () {
      const android = FileBrowserStyle.$Android;
      final motion = android.levelTransition as FileLevelTransition$SlideFade;
      expect(motion.shift, 150);
      expect(motion.coveredScale, 0.95);
      expect(android.section.inset, 12);
      expect(android.section.radius, 16);
      const ios = FileBrowserStyle.$IOS;
      expect(ios.levelTransition, isA<FileLevelTransition$Push>());
      expect(ios.section.radius, 26);
      expect(ios.header.centresTitle, isTrue);
    });

    test('follows the platform as the policy does', () {
      for (final platform in TargetPlatform.values) {
        expect(
          identical(
            FileBrowserStyle.forPlatform(platform),
            FileBrowserStyle.$IOS,
          ),
          identical(
            FileBrowserPolicy.forPlatform(platform),
            FileBrowserPolicy.$IOS,
          ),
          reason: platform.name,
        );
      }
    });

    test('changes the parts given alone', () {
      const android = FileBrowserStyle.$Android;
      final style = android.copyWith(header: FileBrowserStyle.$IOS.header);
      expect(style.header, same(FileBrowserStyle.$IOS.header));
      expect(style.row, same(android.row));
      expect(style.notice, same(android.notice));
    });
  });

  test('the preset of each platform', () {
    for (final platform in TargetPlatform.values) {
      expect(
        FileBrowserPolicy.forPlatform(platform),
        same(switch (platform) {
          TargetPlatform.iOS || TargetPlatform.macOS => FileBrowserPolicy.$IOS,
          _ => FileBrowserPolicy.$Android,
        }),
      );
    }
  });
}

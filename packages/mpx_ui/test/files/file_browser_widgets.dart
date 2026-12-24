import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/mpx_ui.dart';
import 'package:mpx_ui/testing.dart';

import 'file_browser_harness.dart';

const FileRoot device = FileRoot(
  id: FileRootId('device'),
  kind: FileRootKind.deviceStorage,
  reach: FileReach.walked(),
);

/// English words for the browser.
final FileBrowserLabels testLabels = FileBrowserLabels(
  sizes: const FileSizeLabels(
    bytes: 'B',
    kilobytes: 'KB',
    megabytes: 'MB',
    gigabytes: 'GB',
  ),
  title: 'Files',
  back: 'Back',
  search: 'Search',
  clearSearch: 'Clear',
  closeSearch: 'Close search',
  sortByDate: 'By date',
  sortByName: 'By name',
  rootOf: (root) => switch (root.kind) {
    FileRootKind.deviceStorage => const FileBrowserText('Storage', 'Browse'),
    FileRootKind.gallery => const FileBrowserText('Gallery', 'As files'),
    FileRootKind.systemFiles => const FileBrowserText('Choose files'),
    _ => FileBrowserText(root.name ?? 'Root', 'Browse the card'),
  },
  folder: 'Folder',
  recentFiles: 'Recent files',
  sentFiles: 'Used before',
  filesByName: 'Files A-Z',
  loading: 'Loading',
  noFiles: const FileBrowserText('No recent files'),
  emptyFolder: const FileBrowserText('Empty folder', 'Nothing in it'),
  pickedElsewhere: 'Picked elsewhere',
  searchFailed: (query) =>
      FileBrowserText('Search failed', 'Not all of $query'),
  noResults: (query) => FileBrowserText('No results', 'Nothing for $query'),
  noAccess: (access) => FileBrowserText('No access', access.name),
  allowAccess: 'Allow',
  openSettings: 'Settings',
  dateOf: (date) => 'day ${date.day}',
);

/// [BrowserHarness] under a widget tester: the list, and what is put around
/// it.
final class BrowserPump {
  BrowserPump(this.tester);

  final WidgetTester tester;
  final BrowserHarness harness = BrowserHarness();
  final ScrollController scroll = ScrollController();
  final List<(IntakeFile, Rect)> offers = [];

  List<FileBrowserAction> actions = const [];
  FileBrowserLevelBuilder? gallery;
  FilePressBuilder? press;
  Widget? Function(BuildContext, FileBrowserNotice)? noticePicture;
  TextDirection direction = TextDirection.ltr;
  bool disableAnimations = false;
  TextScaler textScaler = TextScaler.noScaling;
  bool offersMenu = true;
  Size size = const Size(400, 700);
  int settingsOpened = 0;
  int thumbnailsAsked = 0;

  late FileBrowserController browser;

  /// [child] with what a text field needs above it.
  Widget app(Widget child) => Localizations(
    locale: const Locale('en'),
    delegates: const [
      DefaultMaterialLocalizations.delegate,
      DefaultWidgetsLocalizations.delegate,
    ],
    // The localizations bring a direction of their own.
    child: Directionality(
      textDirection: direction,
      child: Overlay(
        initialEntries: [
          OverlayEntry(builder: (context) => FocusScope(child: child)),
        ],
      ),
    ),
  );

  /// What the host's own bars cover of the list.
  EdgeInsets padding = EdgeInsets.zero;

  FileBrowserSkin get skin => FileBrowserSkin(
    style: harness.style,
    labels: testLabels,
    press: press,
    noticePicture: noticePicture,
  );

  /// Shows the browser. [around] puts more than the list on the screen.
  Future<void> show({Widget Function(Widget list)? around}) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final clock = PlaybackClock(ticks: ManualPlaybackTickSource());
    final scope = AssetCacheScope(producer: FakeAssetProducer(), clock: clock);
    browser = FileBrowserController(
      source: harness.source,
      intake: harness.intake,
      selection: harness.selection,
      recents: harness.recents,
      search: harness.search,
      policy: harness.policy,
      filter: harness.filter,
      singleSelect: harness.singleSelect,
      pageSize: harness.pageSize,
      onEvent: harness.events.add,
    );
    addTearDown(() {
      browser.dispose();
      scroll.dispose();
      scope.dispose();
      clock.dispose();
    });
    final list = FileBrowserList(
      controller: browser,
      skin: skin,
      scrollController: scroll,
      padding: padding,
      actions: actions,
      gallery: gallery,
      thumbnailOf: (file) {
        thumbnailsAsked++;
        return null;
      },
      onOfferSelect: offersMenu
          ? (file, rect) => offers.add((file, rect))
          : null,
      onOpenSettings: () => settingsOpened++,
    );
    await tester.pumpWidget(
      unthemedHost(
        MediaQuery(
          data: MediaQueryData(
            size: size,
            disableAnimations: disableAnimations,
            textScaler: textScaler,
          ),
          child: Directionality(
            textDirection: direction,
            child: AssetCacheProvider(
              scope: scope,
              child: around?.call(list) ?? list,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// Taps the row called [text] and lets what it leads to end.
  Future<void> tap(String text) async {
    await tester.tap(find.text(text));
    await tester.pump();
    await tester.pump(settled);
    await tester.pump();
  }

  /// The row with [text] on it.
  FileRow row(String text) => tester.widget<FileRow>(
    find.ancestor(of: find.text(text), matching: find.byType(FileRow)).first,
  );

  double topOf(String text) => tester.getTopLeft(find.text(text)).dy;
}

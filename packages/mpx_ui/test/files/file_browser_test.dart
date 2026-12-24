/// The browser as one widget, on both presets: where its pieces stand, what
/// the system's back does, and the media library as its gallery level.
///
/// **Seam:** [FileBrowser] in a route of a Material app, over a
/// [FileBrowserController] on fakes.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';
import 'package:mpx_ui/testing.dart';

import '../library/library_picker_test.dart' show gridLabels, stateLabels;
import 'file_browser_harness.dart';
import 'file_browser_widgets.dart' show testLabels;

/// The insets of a phone with a notch and a home indicator.
const double _notch = 40;
const double _indicator = 30;

/// A [FileBrowser] in a route of its own, 400 x 800.
final class _Page {
  _Page(this.tester, FileBrowserPolicy policy) {
    harness
      ..policy = policy
      ..recents = [
        FakeRecentFiles(
          files: [
            for (var i = 0; i < 20; i++) fileNamed('new$i.txt', day: 28 - i),
          ],
        ),
      ];
  }

  final WidgetTester tester;
  final BrowserHarness harness = BrowserHarness();
  final FakeMediaLibrary library = FakeMediaLibrary(assets: 30);
  final GlobalKey<NavigatorState> navigator = GlobalKey();
  late final FileBrowserController browser;
  int closed = 0;
  LibraryPickerStatusBuilder? statusBuilder;

  FileBrowserPolicy get policy => harness.policy;

  Future<void> show() async {
    tester.view
      ..physicalSize = const Size(400, 800)
      ..devicePixelRatio = 1
      ..padding = const FakeViewPadding(top: _notch, bottom: _indicator);
    addTearDown(tester.view.reset);
    final clock = PlaybackClock(ticks: ManualPlaybackTickSource());
    final scope = AssetCacheScope(producer: FakeAssetProducer(), clock: clock);
    browser = FileBrowserController(
      source: harness.source,
      intake: harness.intake,
      selection: harness.selection,
      recents: harness.recents,
      policy: policy,
      singleSelect: harness.singleSelect,
      onEvent: harness.events.add,
    );
    addTearDown(() async {
      browser.dispose();
      scope.dispose();
      clock.dispose();
      await library.dispose();
    });
    await tester.pumpWidget(
      AssetCacheProvider(
        scope: scope,
        child: MaterialApp(navigatorKey: navigator, home: const Text('host')),
      ),
    );
    unawaited(
      navigator.currentState!.push(
        PageRouteBuilder<void>(
          pageBuilder: (context, _, _) => FileBrowser(
            controller: browser,
            skin: FileBrowserSkin(style: harness.style, labels: testLabels),
            onBack: () => closed++,
            gallery: FileBrowserGallery(
              library: library,
              labels: gridLabels,
              stateLabels: stateLabels,
              statusBuilder: statusBuilder,
            ),
          ),
        ),
      ),
    );
    await settle();
  }

  Future<void> settle() async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    if (isShown) expectThemedText(tester, within: find.byType(FileBrowser));
  }

  Future<void> tap(Finder finder) async {
    await tester.tap(finder);
    await settle();
  }

  /// The keyboard comes up [height] high, over the home indicator.
  Future<void> raiseKeyboard(double height) async {
    tester.view
      ..viewInsets = FakeViewPadding(bottom: height)
      ..padding = const FakeViewPadding(top: _notch);
    await settle();
  }

  Future<void> systemBack() async {
    await tester.binding.handlePopRoute();
    await settle();
  }

  bool get isShown => find.byType(FileBrowser).evaluate().isNotEmpty;

  FileRow row(String name) => tester.widget<FileRow>(
    find.ancestor(of: find.text(name), matching: find.byType(FileRow)),
  );
}

Finder _button(String label) => find.bySemanticsLabel(label);

Finder _cell(int index) => find.byKey(
  ValueKey<MediaKey>(LibraryKeys.libraryKeyOf(FakeMediaLibrary.assetAt(index))),
);

FilePick _asset(int index) => FilePick.asset(FakeMediaLibrary.assetAt(index));

void main() {
  for (final (name, policy) in [
    ('Android', FileBrowserPolicy.$Android),
    ('iOS', FileBrowserPolicy.$IOS),
  ]) {
    group(name, () {
      testWidgets('the header stands under the status bar, the list runs on '
          'to the bottom and its end clears the home indicator', (
        tester,
      ) async {
        final page = _Page(tester, policy);
        await page.show();
        expect(
          tester.getRect(find.byType(FileBrowserHeader)),
          Rect.fromLTWH(0, _notch, 400, page.harness.style.header.height),
        );
        expect(
          tester.getRect(find.byType(FileBrowserList)),
          Rect.fromLTRB(0, _notch + page.harness.style.header.height, 400, 800),
        );
        await tester.fling(
          find.byType(FileBrowserList),
          const Offset(0, -3000),
          5000,
        );
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.byType(FileRow).last).bottom,
          lessThanOrEqualTo(800 - _indicator),
        );
      });

      testWidgets("the system's back closes the search, leaves the level, "
          'then leaves the page', (tester) async {
        final page = _Page(tester, policy);
        await page.show();
        await page.tap(find.text('Card'));
        await page.tap(find.text('Docs'));
        page.browser.openSearch();
        await page.settle();
        await page.systemBack();
        expect(page.browser.search.value.isOpen, isFalse);
        expect(find.text('report.pdf'), findsOneWidget);
        await page.systemBack();
        expect(find.text('notes.txt'), findsOneWidget);
        await page.systemBack();
        expect(page.browser.level, isA<FileBrowserLevel$Root>());
        expect(page.isShown, isTrue);
        await page.systemBack();
        expect(page.isShown, isFalse);
        expect(page.closed, 0, reason: "the route's own pop");
      });

      testWidgets('a burst of system backs in a level change leaves one '
          'level, not the page', (tester) async {
        final page = _Page(tester, policy);
        await page.show();
        await page.tap(find.text('Card'));
        for (var i = 0; i < 4; i++) {
          await tester.binding.handlePopRoute();
          await tester.pump(const Duration(milliseconds: 20));
        }
        await page.settle();
        expect(page.browser.level, isA<FileBrowserLevel$Root>());
        expect(page.isShown, isTrue);
      });

      testWidgets("the header's back at the root is the host's, once for a "
          'burst', (tester) async {
        final semantics = tester.ensureSemantics();
        final page = _Page(tester, policy);
        await page.show();
        for (var i = 0; i < 4; i++) {
          await tester.tap(_button('Back'));
        }
        await page.settle();
        expect(page.closed, 1);
        semantics.dispose();
      });

      testWidgets('the gallery root shows the media library as a level; a '
          'cell picked there is among the selection with the files', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        final page = _Page(tester, policy);
        await page.show();
        page.browser.select(fileNamed('new0.txt', day: 28));
        await page.settle();
        expect(page.library.requestAccessCalls, 0);

        await page.tap(find.text('Gallery'));
        expect(find.byType(FileGalleryLevel), findsOneWidget);
        expect(find.byType(FileRow), findsNothing);
        final switcher = find.byKey(const ValueKey('mpx-album-switcher'));
        expect(
          find.descendant(
            of: find.byType(FileBrowserHeader),
            matching: switcher,
          ),
          findsOneWidget,
        );
        expect(switcher, findsOneWidget);
        // The grid is in the browser's own platform form.
        expect(
          tester.widget<LibraryGrid>(find.byType(LibraryGrid)).policy,
          same(policy.grid),
        );

        for (var i = 0; i < 3; i++) {
          await tester.tap(_cell(2));
        }
        await page.settle();
        expect(tester.widget<LibraryGridCell>(_cell(2)).order, 2);

        await page.tap(_button('Back'));
        expect(find.byType(FileGalleryLevel), findsNothing);
        expect(page.row('new0.txt').selected, isTrue);
        await page.tap(find.text('new1.txt'));
        expect(page.harness.selection.picks, [
          FilePick.file(fileNamed('new0.txt')),
          _asset(2),
          FilePick.file(fileNamed('new1.txt')),
        ]);
        expect(page.harness.eventsOf<FileBrowserEvent$Delivered>(), isEmpty);

        await page.tap(find.text('Gallery'));
        expect(tester.widget<LibraryGridCell>(_cell(2)).order, 2);
        semantics.dispose();
      });

      testWidgets("the gallery level's states are the host's where it draws "
          'them', (tester) async {
        final page = _Page(tester, policy)
          ..statusBuilder = (context, status) =>
              status is LibraryPickerDenied ? const Text('host denied') : null;
        page.library.setAccess(LibraryAccess.denied);
        await page.show();
        await page.tap(find.text('Gallery'));
        expect(find.text('host denied'), findsOneWidget);
        page.library.setAccess(LibraryAccess.restricted);
        await page.settle();
        expect(find.text('Access is restricted'), findsOneWidget);
      });

      testWidgets('leaves with the gallery level open', (tester) async {
        final page = _Page(tester, policy);
        await page.show();
        await page.tap(find.text('Gallery'));
        page.navigator.currentState!.pop();
        await page.settle();
        expect(page.isShown, isFalse);
        expect(tester.takeException(), isNull);
      });
    });
  }

  test('each preset holds the grid of its platform', () {
    expect(FileBrowserPolicy.$Android.grid, same(LibraryGridPolicy.$Android));
    expect(FileBrowserPolicy.$IOS.grid, same(LibraryGridPolicy.$IOS));
  });

  testWidgets('Android searches in the header, over the keyboard the list '
      'ends', (tester) async {
    final semantics = tester.ensureSemantics();
    final page = _Page(tester, FileBrowserPolicy.$Android);
    await page.show();
    await page.tap(_button('Search'));
    await page.raiseKeyboard(300);
    expect(find.byType(FileBrowserSearchField), findsNothing);
    expect(
      tester.getRect(find.byType(TextField)).bottom,
      lessThan(_notch + page.harness.style.header.height),
    );
    expect(tester.getRect(find.byType(FileBrowserList)).bottom, 500);
    semantics.dispose();
  });

  testWidgets('iOS searches in a field over the keyboard, and the last result '
      'clears it', (tester) async {
    final semantics = tester.ensureSemantics();
    final page = _Page(tester, FileBrowserPolicy.$IOS);
    await page.show();
    await page.tap(_button('Search'));
    await page.raiseKeyboard(300);
    final field = tester.getRect(find.byType(FileBrowserSearchField));
    expect(field.bottom, 500);
    expect(field.height, page.harness.style.searchField.outerHeight);
    await tester.enterText(find.byType(TextField), 'new');
    await page.settle();
    await tester.dragFrom(const Offset(200, 300), const Offset(0, -2000));
    await page.settle();
    expect(find.text('new19.txt'), findsOneWidget);
    expect(
      tester.getRect(find.byType(FileRow).last).bottom,
      lessThanOrEqualTo(field.top),
    );
    semantics.dispose();
  });

  testWidgets('without the keyboard the iOS field stands over the home '
      'indicator', (tester) async {
    final page = _Page(tester, FileBrowserPolicy.$IOS);
    await page.show();
    page.browser.openSearch();
    await page.settle();
    expect(
      tester.getRect(find.byType(FileBrowserSearchField)).bottom,
      800 - _indicator,
    );
  });

  testWidgets('opened for one file, a burst on a gallery cell delivers one', (
    tester,
  ) async {
    final page = _Page(tester, FileBrowserPolicy.$Android);
    page.harness.singleSelect = true;
    await page.show();
    await page.tap(find.text('Gallery'));
    for (var i = 0; i < 3; i++) {
      await tester.tap(_cell(1));
    }
    await page.settle();
    expect(page.harness.eventsOf<FileBrowserEvent$Delivered>().single.picks, [
      _asset(1),
    ]);
  });
}

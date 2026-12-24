import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';
import 'package:mpx_ui/testing.dart';

import '../library/library_picker_test.dart' show gridLabels, stateLabels;
import 'file_browser_harness.dart';
import 'file_browser_widgets.dart';

void main() {
  late int left;

  setUp(() => left = 0);

  Future<BrowserPump> show(
    WidgetTester tester, {
    bool hostBack = true,
    TextDirection direction = TextDirection.ltr,
    FilePressBuilder? press,
    Widget? Function(BuildContext, FileBrowserLevel)? title,
  }) async {
    final browser = BrowserPump(tester)
      ..direction = direction
      ..press = press;
    browser.harness.recents = [
      FakeRecentFiles(files: [fileNamed('new0.txt')]),
    ];
    await browser.show(
      around: (list) => browser.app(
        Column(
          children: [
            FileBrowserHeader(
              controller: browser.browser,
              skin: browser.skin,
              onBack: hostBack ? () => left++ : null,
              title: title,
            ),
            Expanded(child: list),
          ],
        ),
      ),
    );
    return browser;
  }

  Finder button(String label) => find.bySemanticsLabel(label);

  Future<void> press(WidgetTester tester, String label) async {
    await tester.tap(button(label));
    await tester.pump();
    await tester.pump(settled);
    await tester.pump();
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
  }

  final header = find.byType(FileBrowserHeader);
  Finder inHeader(String text) =>
      find.descendant(of: header, matching: find.text(text));

  testWidgets('the title and the buttons stand by the measures', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await show(tester);
    expect(tester.getSize(header), const Size(400, 56));
    expect(tester.getRect(button('Back')), const Rect.fromLTWH(6, 5, 46, 46));
    expect(tester.getTopLeft(inHeader('Files')).dx, 76);
    expect(
      tester.getRect(button('By name')),
      const Rect.fromLTWH(400 - 6 - 46, 5, 46, 46),
    );
    expect(tester.getRect(button('Search')).left, 400 - 6 - 46 - 38);
    expectThemedText(tester);
    semantics.dispose();
  });

  testWidgets('right to left mirrors it', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester, direction: TextDirection.rtl);
    expect(tester.getRect(button('Back')).right, 394);
    expect(tester.getTopRight(inHeader('Files')).dx, 400 - 76);
    expect(tester.getRect(button('By name')).left, 6);
    semantics.dispose();
  });

  testWidgets('names the level, and goes back through them to the host', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final browser = await show(tester);
    await browser.tap('Card');
    expect(inHeader('Card'), findsOneWidget);
    expect(inHeader('Files'), findsNothing);
    await browser.tap('Docs');
    expect(inHeader('Docs'), findsOneWidget);
    await press(tester, 'Back');
    await press(tester, 'Back');
    expect(inHeader('Files'), findsOneWidget);
    expect(left, 0);
    await press(tester, 'Back');
    expect(left, 1);
    semantics.dispose();
  });

  testWidgets('a burst on back leaves one level, and the host once', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final browser = await show(tester);
    await browser.tap('Card');
    await browser.tap('Docs');
    for (var i = 0; i < 5; i++) {
      await tester.tap(button('Back'));
    }
    await tester.pump(settled);
    await tester.pump();
    expect(browser.browser.levels.value, hasLength(2));
    await press(tester, 'Back');
    for (var i = 0; i < 5; i++) {
      await tester.tap(button('Back'));
    }
    expect(left, 1);
    await tester.pump(const Duration(seconds: 1));
    semantics.dispose();
  });

  testWidgets('without a host\'s back there is none at the root', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final browser = await show(tester, hostBack: false);
    expect(button('Back'), findsNothing);
    expect(tester.getTopLeft(inHeader('Files')).dx, 24);
    await browser.tap('Card');
    expect(button('Back'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the sort button switches the order and says the other one', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final browser = await show(tester);
    await press(tester, 'By name');
    expect(find.text('Files A-Z'), findsOneWidget);
    expect(button('By date'), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await tester.tap(button(i.isEven ? 'By date' : 'By name'));
      await tester.pump();
    }
    await tester.pump(settled);
    expect(find.text('Files A-Z'), findsOneWidget);
    expect(browser.browser.search.value.isOpen, isFalse);
    semantics.dispose();
  });

  testWidgets('its buttons do not act while a level change runs', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final browser = await show(tester);
    await tester.tap(find.text('Card'));
    await tester.pump();
    expect(browser.browser.change.value, isNotNull);
    for (final label in ['By name', 'Search', 'Back']) {
      for (var i = 0; i < 3; i++) {
        await tester.tap(button(label));
      }
    }
    await tester.pump(settled);
    await tester.pump();
    expect(browser.browser.sort.value, FileSort.date);
    expect(browser.browser.search.value.isOpen, isFalse);
    expect(browser.browser.levels.value, hasLength(2));
    expect(left, 0);
    semantics.dispose();
  });

  testWidgets('the search field takes the title\'s place, the sort hides', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final browser = await show(tester);
    await press(tester, 'Search');
    expect(inHeader('Files'), findsNothing);
    expect(button('By name'), findsNothing);
    expect(tester.testTextInput.isVisible, isTrue);
    await type(tester, 'new');
    expect(browser.browser.query.value, 'new');
    expect(find.text('Card'), findsNothing);
    expect(find.text('new0.txt'), findsOneWidget);
    expectThemedText(tester);

    // Clearing keeps the search and the keyboard.
    await press(tester, 'Clear');
    expect(browser.browser.query.value, isEmpty);
    expect(browser.browser.search.value.isOpen, isTrue);
    expect(find.text('Card'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);
    expect(button('Clear'), findsNothing);

    await tester.tap(button('Back'));
    await tester.pump();
    // The keyboard goes with the first frame, not with the field's last.
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.pump(settled);
    await tester.pump();
    expect(browser.browser.search.value.isOpen, isFalse);
    expect(find.byType(TextField), findsNothing);
    expect(inHeader('Files'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(left, 0);
    semantics.dispose();
  });

  testWidgets('the gallery level has neither search nor sort', (tester) async {
    final semantics = tester.ensureSemantics();
    final browser = await show(tester);
    await browser.tap('Gallery');
    expect(inHeader('Gallery'), findsOneWidget);
    expect(button('Search'), findsNothing);
    expect(button('By name'), findsNothing);
    semantics.dispose();
  });

  testWidgets('a host may build the title of a level', (tester) async {
    final browser = await show(
      tester,
      title: (context, level) => switch (level) {
        FileBrowserLevel$Gallery() => const Text('All albums'),
        _ => null,
      },
    );
    expect(inHeader('Files'), findsOneWidget);
    await browser.tap('Gallery');
    expect(inHeader('All albums'), findsOneWidget);
    expectThemedText(tester);
  });

  testWidgets('a header of the host\'s follows the shown level with the stock '
      'title, the album switcher included', (tester) async {
    final browser = BrowserPump(tester);
    final library = FakeMediaLibrary(assets: 3);
    final albums = LibraryAlbumChoice(library);
    addTearDown(() async {
      albums.dispose();
      await library.dispose();
    });
    await browser.show(
      around: (list) => browser.app(
        Column(
          children: [
            SizedBox(
              height: 40,
              child: FileBrowserTitle(
                controller: browser.browser,
                skin: browser.skin,
                gallery: FileBrowserGallery(
                  library: library,
                  labels: gridLabels,
                  stateLabels: stateLabels,
                ),
                albums: albums,
              ),
            ),
            Expanded(child: list),
          ],
        ),
      ),
    );
    Finder title(String text) => find.descendant(
      of: find.byType(FileBrowserTitle),
      matching: find.text(text),
    );
    expect(title('Files'), findsOneWidget);
    await browser.tap('Card');
    expect(title('Card'), findsOneWidget);
    browser.browser.back();
    await tester.pump(settled);
    browser.browser.open(gallery);
    await tester.pump(settled);
    await tester.pump();
    expect(title('Gallery'), findsOneWidget, reason: 'no album read yet');
    await albums.reload();
    await tester.pump();
    expect(find.byType(LibraryAlbumSwitcher), findsOneWidget);
    expectThemedText(tester);
    browser.browser.back();
    await tester.pump(settled);
  });

  testWidgets('its buttons take the host\'s press feedback', (tester) async {
    final semantics = tester.ensureSemantics();
    final radii = <BorderRadius>{};
    await show(
      tester,
      press: (context, press) {
        radii.add(press.radius);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: press.onTap,
          child: press.child,
        );
      },
    );
    expect(radii, contains(BorderRadius.circular(23)));
    await press(tester, 'Back');
    expect(left, 1);
    semantics.dispose();
  });
}

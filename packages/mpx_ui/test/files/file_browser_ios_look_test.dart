import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';
import 'package:mpx_ui/testing.dart';

import 'file_browser_harness.dart';
import 'file_browser_widgets.dart';

final Finder placeholders = find.byKey(const ValueKey('mpx-file-placeholder'));

void main() {
  Finder button(String label) => find.bySemanticsLabel(label);

  Future<BrowserPump> show(
    WidgetTester tester, {
    int recents = 1,
    Future<void>? hold,
    FakeFileSearchSource? search,
    bool offersMenu = true,
    TextDirection direction = TextDirection.ltr,
    Size size = const Size(400, 1000),
  }) async {
    final browser = BrowserPump(tester)
      ..direction = direction
      ..offersMenu = offersMenu
      ..size = size;
    browser.harness
      ..policy = FileBrowserPolicy.$IOS
      ..search = search
      ..recents = [
        FakeRecentFiles(
          kind: RecentFilesKind.sent,
          files: [
            for (var i = 0; i < recents; i++)
              fileNamed('new$i.txt', size: 1536, day: 28 - i),
          ],
        )..hold = hold,
      ];
    await browser.show(
      around: (list) => browser.app(
        Column(
          children: [
            FileBrowserHeader(controller: browser.browser, skin: browser.skin),
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  list,
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: FileBrowserSearchField(
                      controller: browser.browser,
                      skin: browser.skin,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return browser;
  }

  Future<void> openSearch(WidgetTester tester) async {
    await tester.tap(button('Search'));
    await tester.pump();
    await tester.pump(settled);
    await tester.pump();
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(settled);
    await tester.pump();
  }

  testWidgets('its rows stand by the measures', (tester) async {
    final browser = await show(tester, recents: 2);
    // Under a header of 60: 24, three action rows of 50, then a section
    // header 28 below them and 28 high.
    const rows = 60 + 24 + 3 * 50 + 28 + 28.0;
    expect(
      tester.getRect(find.byType(FileRow).first),
      const Rect.fromLTWH(16, rows, 368, 59),
    );
    expect(
      tester.getTopLeft(find.text('new0.txt')),
      const Offset(16 + 65, rows + 11),
    );
    expect(tester.getTopLeft(find.text('Card')).dx, 16 + 59);
    // An action row has one line.
    expect(find.text('Browse the card'), findsNothing);
    expect(browser.topOf('USED BEFORE'), greaterThan(60 + 24 + 150 + 28));
    expect(tester.getTopLeft(find.text('USED BEFORE')).dx, 16 + 15);
    expectThemedText(tester);
  });

  testWidgets('a wide browser centres its cards', (tester) async {
    await show(tester, size: const Size(1000, 800));
    final row = tester.getRect(find.byType(FileRow));
    expect((row.left, row.width), (163, 674));
  });

  testWidgets('a file says its size and date, a result its size', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await show(tester, recents: 11);
    expect(find.text('1.5 KB • day 28'), findsOneWidget);
    await openSearch(tester);
    await type(tester, 'new0');
    expect(find.text('1.5 KB'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('lines between file rows, none under the last', (tester) async {
    await show(tester, recents: 3);
    final lines = find.descendant(
      of: find.byType(FileBrowserList),
      matching: find.byKey(const ValueKey('mpx-file-divider')),
    );
    // Two of the three action rows, two of the three files.
    expect(lines, findsNWidgets(4));
    final last = tester.getRect(lines.last);
    expect((last.left, last.right), (16 + 65, 384 - 16));
  });

  testWidgets('the search button shows above ten files, or while they load', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await show(tester, recents: 10);
    expect(button('Search'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await show(tester, recents: 11);
    expect(button('Search'), findsOneWidget);
    expect(button('By name'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    final hold = Completer<void>();
    await show(tester, hold: hold.future);
    expect(button('Search'), findsOneWidget);
    expect(find.text('USED BEFORE'), findsOneWidget);
    expect(placeholders, findsNWidgets(11));
    hold.complete();
    await tester.pump();
    await tester.pump();
    expect(button('Search'), findsNothing);
    semantics.dispose();
  });

  testWidgets('nothing typed hides the list, and a tap there closes the '
      'search', (tester) async {
    final semantics = tester.ensureSemantics();
    final browser = await show(tester, recents: 11);
    expect(find.byType(TextField), findsNothing);
    await openSearch(tester);
    expect(find.byType(TextField), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(FileBrowserHeader),
        matching: button('Search'),
      ),
      findsNothing,
    );
    final list = tester.widget<AnimatedOpacity>(
      find.ancestor(
        of: find.text('Card'),
        matching: find.byType(AnimatedOpacity),
      ),
    );
    expect(list.opacity, 0);
    // The row under the finger is not entered.
    for (var i = 0; i < 3; i++) {
      await tester.tapAt(tester.getCenter(find.text('Card')));
    }
    await tester.pump();
    expect(browser.browser.search.value.isOpen, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.pump(settled);
    await tester.pump();
    expect(browser.browser.levels.value, hasLength(1));
    expect(find.byType(TextField), findsNothing);
    semantics.dispose();
  });

  testWidgets('the bottom field stands by the measures, and closes', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final browser = await show(tester, recents: 11);
    await openSearch(tester);
    // 11 from the sides, 10 from the bottom, 48 high, 10 to the button.
    expect(
      tester.getRect(button('Close search').last),
      const Rect.fromLTWH(400 - 11 - 48, 1000 - 10 - 48, 48, 48),
    );
    expect(tester.getTopLeft(find.byType(TextField)).dx, 11 + 41);
    await type(tester, 'new');
    await tester.tap(button('Clear'));
    await tester.pump(settled);
    expect(browser.browser.search.value.isOpen, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
    for (var i = 0; i < 3; i++) {
      await tester.tap(button('Close search').last, warnIfMissed: false);
    }
    await tester.pump();
    await tester.pump(settled);
    await tester.pump();
    expect(browser.browser.search.value.isOpen, isFalse);
    expect(find.byType(TextField), findsNothing);
    semantics.dispose();
  });

  testWidgets('sixteen placeholders stand for results on their way, and '
      'none found is said', (tester) async {
    final semantics = tester.ensureSemantics();
    final hold = Completer<void>();
    await show(
      tester,
      recents: 11,
      size: const Size(400, 1400),
      search: FakeFileSearchSource()..hold = hold.future,
    );
    await openSearch(tester);
    await type(tester, 'zzz');
    expect(placeholders, findsNWidgets(16));
    hold.complete();
    await tester.pump();
    await tester.pump();
    expect(find.text('No results'), findsOneWidget);
    expectThemedText(tester);
    semantics.dispose();
  });

  testWidgets('a long press offers to select, with the row\'s place', (
    tester,
  ) async {
    final browser = await show(tester);
    await tester.longPress(find.text('new0.txt'));
    await tester.pump();
    final [(file, rect)] = browser.offers;
    expect(file.name, 'new0.txt');
    expect(rect, tester.getRect(find.byType(FileRow)));
    expect(browser.browser.selecting.value, isFalse);

    // The host's menu was used.
    browser.browser.select(file);
    await tester.pumpAndSettle();
    expect(browser.browser.selecting.value, isTrue);
    expect(browser.row('new0.txt').selected, isTrue);
    // From here on a long press and a tap mark.
    await tester.longPress(find.text('new0.txt'));
    await tester.pumpAndSettle();
    expect(browser.offers, hasLength(1));
    expect(browser.row('new0.txt').selected, isFalse);
  });

  testWidgets('without a host\'s menu a long press selects', (tester) async {
    final browser = await show(tester, offersMenu: false);
    await tester.longPress(find.text('new0.txt'));
    await tester.pumpAndSettle();
    expect(browser.row('new0.txt').selected, isTrue);
  });

  testWidgets('a tap delivers, a burst once', (tester) async {
    final browser = await show(tester);
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('new0.txt'));
    }
    expect(
      browser.harness.eventsOf<FileBrowserEvent$Delivered>(),
      hasLength(1),
    );
    await tester.pumpAndSettle();
  });

  for (final direction in TextDirection.values) {
    testWidgets('a level is pushed over the one before (${direction.name})', (
      tester,
    ) async {
      final browser = await show(tester, direction: direction);
      final ltr = direction == TextDirection.ltr;
      double start(String text) {
        final rect = tester.getRect(find.text(text).last);
        return ltr ? rect.left : 400 - rect.right;
      }

      await tester.tap(find.text('Card'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final entering = start('Docs');
      expect(entering, inExclusiveRange(16 + 59, 400));
      final covered = start('Gallery');
      expect(covered, inExclusiveRange(16 + 59 - 0.3 * 400, 16 + 59));
      await tester.pump(settled);
      await tester.pump();
      expect(start('Docs'), 16 + 59);
      expect(browser.browser.change.value, isNull);
    });
  }
}

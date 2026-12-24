import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';

import '../golden_baseline.dart';
import 'file_browser_harness.dart';
import 'file_browser_widgets.dart';

void main() {
  useGoldenBaselines('test/files/file_browser_golden_test.dart');

  for (final (platform, policy) in [
    ('android', FileBrowserPolicy.$Android),
    ('ios', FileBrowserPolicy.$IOS),
  ]) {
    Future<BrowserPump> show(
      WidgetTester tester, {
      TextDirection direction = TextDirection.ltr,
      Future<void>? hold,
    }) async {
      final browser = BrowserPump(tester)
        ..direction = direction
        ..size = const Size(360, 640);
      browser.harness
        ..policy = policy
        ..source.addRoot(device)
        ..search = FakeFileSearchSource(
          sections: [
            FileSearchSection('Elsewhere', [
              fileNamed('nothing.csv', size: 2048),
              fileNamed('another.zip', size: 3 << 20),
            ]),
          ],
        )
        ..recents = [
          FakeRecentFiles(
            files: [
              fileNamed('notes.txt', size: 1536, day: 28),
              fileNamed('a-long-name-of-a-report.pdf', day: 27),
              for (var i = 0; i < 10; i++) fileNamed('table$i.xls', day: i + 1),
            ],
          )..hold = hold,
        ];
      await browser.show(
        around: (list) => browser.app(
          ColoredBox(
            color: const Color(0xFF000000),
            child: Column(
              children: [
                FileBrowserHeader(
                  controller: browser.browser,
                  skin: browser.skin,
                  onBack: () {},
                ),
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      list,
                      if (policy.searchPlacement == FileSearchPlacement.bottom)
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
        ),
      );
      return browser;
    }

    Future<void> matches(String name) => expectLater(
      find.byType(Overlay),
      matchesGoldenFile('goldens/file_browser_${platform}_$name.png'),
    );

    for (final direction in TextDirection.values) {
      testWidgets('the root ($platform, ${direction.name})', (tester) async {
        final browser = await show(tester, direction: direction);
        browser.browser.select(fileNamed('notes.txt', size: 1536, day: 28));
        await tester.pumpAndSettle();
        await matches('root_${direction.name}');
      });

      testWidgets('results ($platform, ${direction.name})', (tester) async {
        final browser = await show(tester, direction: direction);
        browser.browser.openSearch();
        await tester.pump();
        await tester.enterText(find.byType(TextField), 'not');
        await tester.pump(const Duration(milliseconds: 700));
        await tester.pump(settled);
        await tester.pump();
        await matches('results_${direction.name}');
      });

      testWidgets('halfway into a level ($platform, ${direction.name})', (
        tester,
      ) async {
        final browser = await show(tester, direction: direction);
        browser.browser.open(card);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        await matches('change_${direction.name}');
        await tester.pump(settled);
      });
    }

    testWidgets('recent files that load ($platform)', (tester) async {
      final hold = Completer<void>();
      await show(tester, hold: hold.future);
      await tester.pump(const Duration(milliseconds: 650));
      await matches('loading');
    });

    testWidgets('an empty folder ($platform)', (tester) async {
      final browser = await show(tester);
      browser.harness.source.setLevel(card.id, FolderPath.top, []);
      browser.browser.open(card);
      await tester.pump();
      await tester.pump(settled);
      await tester.pump(settled);
      await matches('empty');
    });
  }
}

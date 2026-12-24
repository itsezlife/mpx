import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';
import 'package:mpx_ui/src/files/file_notice.dart';
import 'package:mpx_ui/testing.dart';

import 'file_browser_harness.dart';
import 'file_browser_widgets.dart';

final Finder placeholders = find.byKey(const ValueKey('mpx-file-placeholder'));

List<IntakeFile> _files(int count) => [
  for (var i = 0; i < count; i++)
    fileNamed('f${i.toString().padLeft(3, '0')}.txt'),
];

void main() {
  group('the root level', () {
    testWidgets('lists the roots, the host\'s actions, then the recent files '
        'under their header', (tester) async {
      final browser = BrowserPump(tester);
      browser.harness.recents = [
        FakeRecentFiles(files: [fileNamed('new.txt', size: 1536)]),
      ];
      var scans = 0;
      browser.actions = [
        FileBrowserAction(
          label: 'Scan',
          glyph: const SizedBox(),
          onTap: () => scans++,
        ),
      ];
      await browser.show();
      expect(
        [
          for (final text in [
            'Card',
            'Gallery',
            'Choose files',
            'Scan',
            'Recent files',
            'new.txt',
            '1.5 KB',
          ])
            browser.topOf(text),
        ],
        orderedEquals(
          <double>[
            for (final text in [
              'Card',
              'Gallery',
              'Choose files',
              'Scan',
              'Recent files',
              'new.txt',
              '1.5 KB',
            ])
              browser.topOf(text),
          ]..sort(),
        ),
      );
      expectThemedText(tester);
      await browser.tap('Scan');
      expect(scans, 1);
    });

    testWidgets('its cards and rows stand by the measures', (tester) async {
      final browser = BrowserPump(tester);
      browser.harness.recents = [
        FakeRecentFiles(files: [fileNamed('new.txt')]),
      ];
      await browser.show();
      // 12 above, three rows of 64, 12 between the cards, a header of 40.
      expect(
        tester.getTopLeft(find.text('Card')),
        const Offset(12 + 72, 12 + 9),
      );
      expect(
        tester.getRect(find.byType(FileRow)),
        const Rect.fromLTWH(12, 12 + 3 * 64 + 12 + 40, 376, 64),
      );
    });

    testWidgets('the header says the order, and where the files are from', (
      tester,
    ) async {
      final browser = BrowserPump(tester);
      browser.harness.recents = [
        FakeRecentFiles(files: [fileNamed('new.txt')]),
      ];
      await browser.show();
      browser.browser.toggleSort();
      await tester.pump();
      expect(find.text('Files A-Z'), findsOneWidget);

      final sent = BrowserPump(tester);
      sent.harness.recents = [
        FakeRecentFiles(
          kind: RecentFilesKind.sent,
          files: [fileNamed('old.txt')],
        ),
      ];
      await tester.pumpWidget(const SizedBox());
      await sent.show();
      expect(find.text('Used before'), findsOneWidget);
    });

    testWidgets('recent files that load show their header over placeholders', (
      tester,
    ) async {
      final browser = BrowserPump(tester);
      final hold = Completer<void>();
      browser.harness.recents = [
        FakeRecentFiles(files: [fileNamed('new.txt')])..hold = hold.future,
      ];
      await browser.show();
      expect(find.text('Recent files'), findsOneWidget);
      expect(placeholders, findsWidgets);
      hold.complete();
      await tester.pump();
      await tester.pump();
      expect(placeholders, findsNothing);
      expect(find.text('new.txt'), findsOneWidget);
    });

    testWidgets('no recent file leaves the roots over the notice; files that '
        'could not be read are left out', (tester) async {
      final none = BrowserPump(tester);
      none.harness.recents = [FakeRecentFiles()];
      await none.show();
      expect(find.text('Card'), findsOneWidget);
      expect(find.text('No recent files'), findsOneWidget);
      expectThemedText(tester);

      await tester.pumpWidget(const SizedBox());
      final failed = BrowserPump(tester);
      failed.harness.recents = [FakeRecentFiles()..failure = 'broken'];
      await failed.show();
      expect(find.text('Card'), findsOneWidget);
      expect(find.text('Recent files'), findsNothing);
      expect(find.text('No recent files'), findsNothing);
    });

    testWidgets('a state without files stands clear of what covers the bottom, '
        'and the list has nowhere to scroll', (tester) async {
      final browser = BrowserPump(tester);
      browser.harness.recents = [FakeRecentFiles()];
      browser.padding = const EdgeInsets.only(bottom: 200);
      await browser.show();
      final notice = tester.getRect(find.byType(FileNotice));
      expect(notice.bottom, lessThanOrEqualTo(browser.size.height - 200));
      expect(browser.scroll.position.maxScrollExtent, 0);
    });

    testWidgets('a burst on a host\'s action runs it once', (tester) async {
      final browser = BrowserPump(tester);
      var scans = 0;
      browser.actions = [
        FileBrowserAction(
          label: 'Scan',
          glyph: const SizedBox(),
          onTap: () => scans++,
        ),
      ];
      await browser.show();
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.text('Scan'));
      }
      expect(scans, 1);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Scan'));
      expect(scans, 2);
    });
  });

  group('a folder', () {
    testWidgets('shows folders and files, and what they are', (tester) async {
      final browser = BrowserPump(tester);
      await browser.show();
      await browser.tap('Card');
      expect(find.text('Folder'), findsOneWidget);
      expect(browser.topOf('Docs'), lessThan(browser.topOf('notes.txt')));
      await browser.tap('Docs');
      expect(find.text('report.pdf'), findsOneWidget);
      expect(find.text('notes.txt'), findsNothing);
    });

    testWidgets('a line under a folder row, none under a file row', (
      tester,
    ) async {
      final browser = BrowserPump(tester);
      browser.harness.source.setLevel(card.id, FolderPath.top, [
        docs,
        FileEntry.file(fileNamed('a.txt')),
        FileEntry.file(fileNamed('b.txt')),
      ]);
      await browser.show();
      await browser.tap('Card');
      final line = find.byKey(const ValueKey('mpx-file-divider'));
      expect(line, findsOneWidget);
      expect(
        tester.getRect(line),
        const Rect.fromLTRB(12 + 72, 12 + 64 - 1, 388, 12 + 64),
      );
    });

    testWidgets('that loads shows placeholders; an empty one its notice', (
      tester,
    ) async {
      final browser = BrowserPump(tester);
      final hold = Completer<void>();
      browser.harness.source.setLevel(card.id, FolderPath.top, []);
      await browser.show();
      browser.harness.source.hold = hold.future;
      await browser.tap('Card');
      expect(placeholders, findsWidgets);
      hold.complete();
      await tester.pump();
      await tester.pump();
      expect(placeholders, findsNothing);
      expect(find.text('Empty folder'), findsOneWidget);
      expect(find.text('Nothing in it'), findsOneWidget);
      expectThemedText(tester);
    });

    testWidgets('of a root that does not open offers what helps', (
      tester,
    ) async {
      final browser = BrowserPump(tester);
      browser.harness.source.setAccess(card.id, FileRootAccess.denied);
      await browser.show();
      await browser.tap('Card');
      expect(find.text('No access'), findsOneWidget);
      expect(find.text('Allow'), findsNothing);
      expect(find.text('Settings'), findsOneWidget);
    });

    testWidgets('a notice takes the host\'s picture over the stock words, '
        'where it has one', (tester) async {
      final browser = BrowserPump(tester)
        ..noticePicture = (context, notice) => switch (notice) {
          FileBrowserNotice$EmptyFolder() => const ColoredBox(
            key: ValueKey('picture'),
            color: Color(0xFF00FF00),
          ),
          _ => null,
        };
      browser.harness.source.setLevel(card.id, FolderPath.top, const []);
      await browser.show();
      final picture = find.byKey(const ValueKey('picture'));
      expect(find.text('No recent files'), findsOneWidget);
      expect(picture, findsNothing);
      await browser.tap('Card');
      expect(tester.getSize(picture), const Size.square(117));
      expect(
        tester.getRect(picture).bottom,
        lessThan(browser.topOf('Empty folder')),
      );
      expect(find.text('Nothing in it'), findsOneWidget);
      expectThemedText(tester);
    });

    testWidgets('a burst on the settings button of a refused root opens them '
        'once', (tester) async {
      final browser = BrowserPump(tester);
      browser.harness.source.setAccess(card.id, FileRootAccess.denied);
      await browser.show();
      await browser.tap('Card');
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.text('Settings'));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(browser.settingsOpened, 1);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Settings'));
      expect(browser.settingsOpened, 2);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('pages in as its end comes near', (tester) async {
      final browser = BrowserPump(tester);
      browser.harness
        ..pageSize = 20
        ..source.setLevel(card.id, FolderPath.top, [
          for (final file in _files(100)) FileEntry.file(file),
        ]);
      await browser.show();
      await browser.tap('Card');
      int read() {
        final level = browser.browser.level as FileBrowserLevel$Folder;
        return (level.phase.value as FileLevelPhase$Ready).entries.length;
      }

      final first = read();
      expect(first, lessThan(100));
      browser.scroll.jumpTo(browser.scroll.position.maxScrollExtent);
      await tester.pump();
      await tester.pump();
      expect(read(), greaterThan(first));
    });
  });

  group('picks', () {
    testWidgets('a tap toggles the check, a burst toggles each time', (
      tester,
    ) async {
      final browser = BrowserPump(tester);
      browser.harness.recents = [
        FakeRecentFiles(files: [fileNamed('new.txt')]),
      ];
      await browser.show();
      await browser.tap('new.txt');
      expect(browser.row('new.txt').selected, isTrue);
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.text('new.txt'));
      }
      await tester.pump();
      expect(browser.row('new.txt').selected, isTrue);
    });

    testWidgets('a file the filter leaves out is dimmed and told', (
      tester,
    ) async {
      final browser = BrowserPump(tester);
      browser.harness
        ..filter = FileFilter.where((pick) => false)
        ..recents = [
          FakeRecentFiles(files: [fileNamed('new.txt')]),
        ];
      await browser.show();
      expect(browser.row('new.txt').enabled, isFalse);
      await browser.tap('new.txt');
      expect(
        browser.harness.eventsOf<FileBrowserEvent$Refused>(),
        hasLength(1),
      );
    });
  });

  group('a level change', () {
    testWidgets('slides and fades the new level in over the old one', (
      tester,
    ) async {
      final browser = BrowserPump(tester);
      await browser.show();
      final folderRow = browser.topOf('Card');
      expect(folderRow, greaterThan(0));
      await tester.tap(find.text('Card'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      // Both are drawn, neither at rest.
      final x = tester.getTopLeft(find.text('Docs')).dx;
      expect(x, inExclusiveRange(84, 84 + 150));
      expect(tester.getTopLeft(find.text('Gallery')).dx, greaterThan(84));
      await tester.pump(const Duration(milliseconds: 111));
      await tester.pump();
      expect(find.text('Gallery'), findsNothing);
      expect(tester.getTopLeft(find.text('Docs')).dx, 84);
    });

    testWidgets('mirrors right to left', (tester) async {
      final browser = BrowserPump(tester)..direction = TextDirection.rtl;
      await browser.show();
      await tester.tap(find.text('Card'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.getTopRight(find.text('Docs')).dx, lessThan(400 - 84));
      await tester.pump(settled);
      await tester.pump();
      expect(tester.getTopRight(find.text('Docs')).dx, 400 - 84);
    });

    testWidgets('takes no tap while it runs', (tester) async {
      final browser = BrowserPump(tester);
      await browser.show();
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.text('Card'), warnIfMissed: false);
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(find.text('Docs'), warnIfMissed: false);
      await tester.pump(settled);
      await tester.pump();
      expect(browser.browser.levels.value, hasLength(2));
      expect(find.text('notes.txt'), findsOneWidget);
    });

    testWidgets('without motion is over at once', (tester) async {
      final browser = BrowserPump(tester)..disableAnimations = true;
      await browser.show();
      await tester.tap(find.text('Card'));
      await tester.pump();
      await tester.pump();
      expect(browser.browser.change.value, isNull);
      expect(find.text('Gallery'), findsNothing);
      expect(find.text('Docs'), findsOneWidget);
      await tester.pump(settled);
    });

    testWidgets('back shows the level where it was scrolled to', (
      tester,
    ) async {
      final browser = BrowserPump(tester);
      browser.harness.source.setLevel(card.id, FolderPath.top, [
        docs,
        for (final file in _files(50)) FileEntry.file(file),
      ]);
      await browser.show();
      await browser.tap('Card');
      browser.scroll.jumpTo(30);
      await tester.pump();
      await browser.tap('Docs');
      expect(browser.scroll.offset, 0);
      browser.browser.back();
      await tester.pump();
      // From the first frame on, not after a jump.
      expect(browser.scroll.offset, 30);
      await tester.pump(settled);
      await tester.pump();
      expect(browser.scroll.offset, 30);
      expect(browser.scroll.positions, hasLength(1));
    });
  });

  testWidgets('back to a place far down builds only the rows there', (
    tester,
  ) async {
    final browser = BrowserPump(tester);
    browser.harness
      ..pageSize = 3000
      ..source.setLevel(card.id, FolderPath.top, [
        docs,
        for (final file in _files(2000)) FileEntry.file(file),
      ]);
    await browser.show();
    await browser.tap('Card');
    browser.scroll.jumpTo(60000);
    await tester.pump();
    browser.browser.enter(docs);
    await tester.pump(settled);
    await tester.pump();
    browser.thumbnailsAsked = 0;
    browser.browser.back();
    await tester.pump();
    expect(browser.scroll.offset, 60000);
    expect(browser.thumbnailsAsked, inInclusiveRange(5, 40));
    await tester.pump(settled);
  });

  group('the gallery level', () {
    testWidgets('is the host\'s to build', (tester) async {
      final browser = BrowserPump(tester)
        ..gallery = (context, level) => Text(
          'grid of ${level.root.id.value}',
          style: const TextStyle(fontSize: 10),
        );
      await browser.show();
      await browser.tap('Gallery');
      expect(find.text('grid of gallery'), findsOneWidget);
    });

    testWidgets('is empty without a builder', (tester) async {
      final browser = BrowserPump(tester);
      await browser.show();
      await browser.tap('Gallery');
      expect(browser.browser.level, isA<FileBrowserLevel$Gallery>());
      expect(find.byType(Text), findsNothing);
    });
  });

  group('the search', () {
    Future<BrowserPump> searched(
      WidgetTester tester,
      String query, {
      FakeFileSearchSource? source,
      FileBrowserPolicy policy = FileBrowserPolicy.$Android,
    }) async {
      final browser = BrowserPump(tester);
      browser.harness
        ..policy = policy
        ..search = source
        ..recents = [
          FakeRecentFiles(
            files: [fileNamed('report.pdf'), fileNamed('notes.txt')],
          ),
        ];
      await browser.show();
      browser.browser.openSearch();
      await tester.pump();
      browser.browser.typeQuery(query);
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      return browser;
    }

    testWidgets('shows the level until something is typed', (tester) async {
      final browser = BrowserPump(tester);
      await browser.show();
      browser.browser.openSearch();
      await tester.pump();
      expect(find.text('Card'), findsOneWidget);
    });

    testWidgets('shows local matches, then the remote sections', (
      tester,
    ) async {
      final browser = await searched(
        tester,
        'rep',
        source: FakeFileSearchSource(
          sections: [
            FileSearchSection('Elsewhere', [fileNamed('reply.txt')]),
          ],
        ),
      );
      expect(find.text('Card'), findsNothing);
      expect(find.text('notes.txt'), findsNothing);
      expect(browser.topOf('report.pdf'), lessThan(browser.topOf('Elsewhere')));
      expect(browser.topOf('Elsewhere'), lessThan(browser.topOf('reply.txt')));
      await browser.tap('reply.txt');
      expect(browser.row('reply.txt').selected, isTrue);
      expectThemedText(tester);
    });

    testWidgets('shows placeholders while the host\'s source is asked', (
      tester,
    ) async {
      final hold = Completer<void>();
      await searched(
        tester,
        'rep',
        source: FakeFileSearchSource()..hold = hold.future,
      );
      expect(find.text('report.pdf'), findsOneWidget);
      expect(placeholders, findsWidgets);
      hold.complete();
      await tester.pump();
      await tester.pump();
      expect(placeholders, findsNothing);
    });

    testWidgets('that finds nothing says so', (tester) async {
      final browser = await searched(tester, 'zzz');
      expect(find.text('No results'), findsOneWidget);
      expect(find.text('Nothing for zzz'), findsOneWidget);
      browser.browser.closeSearch();
      await tester.pump();
      expect(find.text('Card'), findsOneWidget);
    });
  });

  group('a host\'s search that failed', () {
    for (final (name, policy) in [
      ('Android', FileBrowserPolicy.$Android),
      ('iOS', FileBrowserPolicy.$IOS),
    ]) {
      testWidgets('leaves the local matches, and says so without one '
          '($name)', (tester) async {
        final browser = BrowserPump(tester);
        browser.harness
          ..policy = policy
          ..search = (FakeFileSearchSource()..failure = 'offline')
          ..recents = [
            FakeRecentFiles(files: [fileNamed('report.pdf')]),
          ];
        await browser.show();
        browser.browser.openSearch();
        Future<void> type(String query) async {
          browser.browser.typeQuery(query);
          await tester.pump(const Duration(milliseconds: 700));
          await tester.pump(const Duration(milliseconds: 700));
        }

        await type('rep');
        expect(find.text('report.pdf'), findsOneWidget);
        expect(find.text('Search failed'), findsNothing);
        await type('zzz');
        expect(find.text('Search failed'), findsOneWidget);
        expect(find.text('Not all of zzz'), findsOneWidget);
        expect(find.text('No results'), findsNothing);
        expectThemedText(tester);
      });
    }
  });

  group('files picked elsewhere', () {
    for (final (name, policy, header) in [
      ('Android', FileBrowserPolicy.$Android, 'Picked elsewhere'),
      ('iOS', FileBrowserPolicy.$IOS, 'PICKED ELSEWHERE'),
    ]) {
      testWidgets('stand over the recent files, and a burst of taps lets one '
          'go ($name)', (tester) async {
        final browser = BrowserPump(tester);
        browser.harness
          ..policy = policy
          ..recents = [
            FakeRecentFiles(files: [fileNamed('new.txt')]),
          ];
        await browser.show();
        expect(find.text(header), findsNothing);
        browser.harness.intake.enqueuePick([
          fileNamed('one.txt'),
          fileNamed('two.txt'),
        ]);
        await browser.tap('Choose files');
        expect(browser.row('one.txt').selected, isTrue);
        expect(browser.topOf('Choose files'), lessThan(browser.topOf(header)));
        expect(browser.topOf(header), lessThan(browser.topOf('one.txt')));
        expect(browser.topOf('two.txt'), lessThan(browser.topOf('new.txt')));
        expectThemedText(tester);

        // What stands under the finger moves up into the place.
        final place = tester.getCenter(find.text('one.txt'));
        for (var i = 0; i < 4; i++) {
          await tester.tapAt(place);
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(browser.harness.selection.picks, [
          FilePick.file(fileNamed('two.txt')),
        ]);
        expect(find.text('one.txt'), findsNothing);
        await tester.pump(const Duration(seconds: 1));
        for (var i = 0; i < 4; i++) {
          await tester.tapAt(place);
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(browser.harness.selection.isEmpty, isTrue);
        expect(find.text(header), findsNothing);
        expect(browser.harness.eventsOf<FileBrowserEvent$Delivered>(), isEmpty);
        await tester.pump(const Duration(seconds: 1));
      });
    }
  });

  testWidgets('the rows are buttons, the headers headers', (tester) async {
    final semantics = tester.ensureSemantics();
    final browser = BrowserPump(tester);
    browser.harness.recents = [
      FakeRecentFiles(files: [fileNamed('new.txt')]),
    ];
    await browser.show();
    expect(
      tester.getSemantics(find.text('Recent files')),
      matchesSemantics(label: 'Recent files', isHeader: true),
    );
    expect(find.semantics.byLabel('Card, Browse the card'), findsOne);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Card, Browse the card')),
      matchesSemantics(
        label: 'Card, Browse the card',
        isButton: true,
        hasTapAction: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('a larger text scale grows the rows', (tester) async {
    final browser = BrowserPump(tester)
      ..textScaler = const TextScaler.linear(2.5);
    browser.harness.recents = [
      FakeRecentFiles(files: [fileNamed('new.txt')]),
    ];
    await browser.show();
    expect(
      browser.topOf('Gallery'),
      greaterThanOrEqualTo(
        tester.getBottomLeft(find.text('Browse the card')).dy,
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a host\'s press feedback is on every row', (tester) async {
    final browser = BrowserPump(tester);
    var built = 0;
    browser
      ..harness.recents = [
        FakeRecentFiles(files: [fileNamed('new.txt')]),
      ]
      ..press = (context, press) {
        built++;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: press.onTap,
          child: press.child,
        );
      };
    await browser.show();
    expect(built, greaterThanOrEqualTo(4));
    expect(find.byKey(const ValueKey('mpx-file-press')), findsNothing);
    await browser.tap('Card');
    expect(find.text('Docs'), findsOneWidget);
  });

  testWidgets('a mouse scrolls it too', (tester) async {
    final browser = BrowserPump(tester);
    browser.harness.recents = [FakeRecentFiles(files: _files(40))];
    await browser.show();
    final pointer = TestPointer(1, PointerDeviceKind.mouse)
      ..hover(const Offset(200, 300));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
    await tester.pump();
    expect(browser.scroll.offset, 120);
    expect(browser.browser.level.scrollOffset, 120);
  });
}

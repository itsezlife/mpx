/// The file browser page picks files and library items and says so in its
/// line, on both looks; its demo folder is browsed as a real one.
///
/// **Seams:** [FilesPage] over a [FilesDemo] of fakes, and [DemoFolder] with
/// [DemoSentFiles] over a temporary directory.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_example/files/files_demo.dart';
import 'package:mpx_example/files/files_page.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';
import 'package:mpx_ui/testing.dart';

IntakeFile _file(String name, {int size = 10}) => IntakeFile(
  source: IntakeSource.path('/$name'),
  name: name,
  size: size,
  modified: DateTime(2026, 5, 4),
);

const FileRoot _gallery = FileRoot(
  id: FileRootId('gallery'),
  kind: FileRootKind.gallery,
  reach: FileReach.mediaLibrary(),
);

void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expectThemedText(tester);
  }

  Future<void> open(WidgetTester tester, TargetPlatform platform) async {
    final library = FakeMediaLibrary(assets: 9);
    final clock = PlaybackClock(ticks: ManualPlaybackTickSource());
    addTearDown(() async {
      await library.dispose();
      clock.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: platform),
        home: FilesPage(
          library: library,
          clock: clock,
          open: () async => FilesDemo(
            source: FakeFileSource()..addRoot(_gallery),
            intake: FakeFileIntake(),
            recents: [
              DemoSentFiles([
                _file('notes.txt'),
                _file('plan.pdf'),
                _file('nothing.txt', size: 0),
              ]),
            ],
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Finder cell(int index) => find.byKey(
    ValueKey<MediaKey>(
      LibraryKeys.libraryKeyOf(FakeMediaLibrary.assetAt(index)),
    ),
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await settle(tester);
  }

  testWidgets('Android: files and a library item join one selection, and a '
      'refusal is said', (tester) async {
    await open(tester, TargetPlatform.android);
    expect(find.text('Nothing picked'), findsOneWidget);
    await tap(tester, find.text('notes.txt'));
    expect(find.text('Selected 1: notes.txt'), findsOneWidget);
    await tap(tester, find.text('nothing.txt'));
    expect(find.text('The file is empty'), findsOneWidget);
    await tap(tester, find.text('Gallery'));
    await tap(tester, cell(0));
    expect(find.textContaining('Selected 2: notes.txt, '), findsOneWidget);
  });

  testWidgets('iOS: a tap delivers, again and again; a file held down is '
      'selected from the menu', (tester) async {
    await open(tester, TargetPlatform.iOS);
    await tap(tester, find.text('notes.txt'));
    expect(find.text('Delivered: notes.txt'), findsOneWidget);
    await tap(tester, find.text('plan.pdf'));
    expect(find.text('Delivered: plan.pdf'), findsOneWidget);
    await tester.longPress(find.text('notes.txt'));
    await settle(tester);
    await tap(tester, find.text('Select'));
    await tap(tester, find.text('plan.pdf'));
    expect(find.text('Selected 2: notes.txt, plan.pdf'), findsOneWidget);
  });

  test('the demo folder is written once and browsed by level', () async {
    final parent = await Directory.systemTemp.createTemp('files_demo_test');
    addTearDown(() => parent.delete(recursive: true));
    final folder = await DemoFolder.create(parent);
    expect((await DemoFolder.create(parent)).path, folder.path);
    expect(parent.listSync(), hasLength(1));

    const root = FileRootId('demo');
    final source = DirectoryFileSource(id: root, path: folder.path);
    addTearDown(source.dispose);
    final top = await source.page(root, FolderPath.top, offset: 0, limit: 100);
    expect(
      [for (final entry in top.entries.take(2)) entry.name],
      ['Empty', 'Projects'],
    );
    final sent = DemoSentFiles(await folder.files());
    final page = await sent.page(limit: 100) as RecentFilesOutcome$Page;
    expect(page.files.first.name, 'Notes.txt');
    // Enough of them for the search button of either look.
    expect(page.files.length, greaterThan(10));
  });

  test('the sent files meet the contract of recent files by page', () async {
    final sent = DemoSentFiles([for (var i = 0; i < 5; i++) _file('$i.txt')]);
    final first = await sent.page(limit: 3) as RecentFilesOutcome$Page;
    final rest =
        await sent.page(limit: 3, cursor: first.next)
            as RecentFilesOutcome$Page;
    expect((first.files.length, rest.files.length, rest.next), (3, 2, null));
    expect(
      await DemoSentFiles(const []).page(limit: 3),
      const RecentFilesOutcome.nothing(),
    );
  });
}

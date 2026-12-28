import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_library/src/files/file_entry.dart';
import 'package:mpx_library/src/files/file_root.dart';
import 'package:mpx_library/src/files/file_sort.dart';
import 'package:mpx_library/src/files/file_source.dart';

/// What a [FileSource] contract run needs.
///
/// The harness arranges the storage behind the source: a fake scripts it, a
/// platform run lays out a folder and answers for the system.
final class FileSourceHarness {
  /// Creates a harness over [source].
  const FileSourceHarness({
    required this.source,
    required this.walked,
    required this.takeAway,
    this.withholdAccess,
    this.entry,
  });

  /// The source under test, fresh for each test.
  final FileSource source;

  /// A walked root the source offers, available, whose first level holds:
  /// the folders `beta` and `Alpha` (with one file, `inner.txt`), a hidden
  /// folder and a hidden file, and the files `b.txt` (the newest), `A.txt`
  /// (the oldest) and `c.txt`.
  final FileRootId walked;

  /// Makes [walked] go away, as a removed volume does, and completes when
  /// the source had the chance to notice.
  final Future<void> Function() takeAway;

  /// Makes [walked] need a grant the user will give when asked; null when
  /// the source asks for nothing.
  final Future<void> Function()? withholdAccess;

  /// A root of the source that is not walked; null when it has none.
  final FileRootId? entry;
}

/// The contract every [FileSource] meets; see its documentation.
abstract final class FileSourceContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test;
  /// the source is disposed after it.
  static void run(Future<FileSourceHarness> Function() create) {
    group('FileSource contract', () {
      late FileSourceHarness harness;
      late FileSource source;

      setUp(() async {
        harness = await create();
        source = harness.source;
      });
      tearDown(() => source.dispose());

      Future<FileLevelPage> page({
        FolderPath path = FolderPath.top,
        int offset = 0,
        int limit = 100,
        FileSort sort = FileSort.name,
      }) => source.page(
        harness.walked,
        path,
        offset: offset,
        limit: limit,
        sort: sort,
      );

      List<String> names(Iterable<FileEntry> entries) => [
        for (final entry in entries) entry.name,
      ];

      test(
        'roots have distinct ids, and the walked one is available',
        () async {
          final roots = await source.roots();
          expect(roots.map((r) => r.id).toSet(), hasLength(roots.length));
          final root = roots.singleWhere((r) => r.id == harness.walked);
          expect(root.reach, const FileReach.walked());
          expect(source.accessOf(root.id), FileRootAccess.available);
        },
      );

      test('a level has its folders first, by name, then its files by the '
          'sort, and no hidden entry', () async {
        await source.roots();
        final byName = await page();
        expect(names(byName.entries), [
          'Alpha',
          'beta',
          'A.txt',
          'b.txt',
          'c.txt',
        ]);
        expect(byName.entries.take(2), everyElement(isA<FileEntry$Folder>()));
        final byDate = await page(sort: FileSort.date);
        expect(names(byDate.entries), [
          'Alpha',
          'beta',
          'b.txt',
          'c.txt',
          'A.txt',
        ]);
      });

      test('a folder entry names the level under it', () async {
        await source.roots();
        final folder = (await page()).entries.first as FileEntry$Folder;
        final inner = await page(path: folder.path);
        expect(names(inner.entries), ['inner.txt']);
      });

      test('pages are gap-free, without duplicates, and empty past the '
          'end', () async {
        await source.roots();
        final read = <FileEntry>[];
        for (var offset = 0; ; offset = read.length) {
          final next = await page(offset: offset, limit: 2);
          expect(next.offset, offset);
          expect(next.total, 5);
          expect(next.entries.length, lessThanOrEqualTo(2));
          read.addAll(next.entries);
          if (next.isLast) break;
        }
        expect(read, (await page()).entries);
        final past = await page(offset: 50);
        expect(past.entries, isEmpty);
        expect(past.isLast, isTrue);
      });

      test('a window outside the level is refused', () async {
        await source.roots();
        await expectLater(page(offset: -1), throwsArgumentError);
        await expectLater(page(limit: 0), throwsArgumentError);
      });

      test('a level that is not there fails unreadable', () async {
        await source.roots();
        await expectLater(
          page(path: const FolderPath('nowhere')),
          throwsA(isA<FileLevelUnreadable>()),
        );
      });

      test('a root that goes away leaves the roots, is gone, and says '
          'so', () async {
        await source.roots();
        var changes = 0;
        var rootChanges = 0;
        source.changesOf(harness.walked).addListener(() => changes++);
        source.rootsChanged.addListener(() => rootChanges++);
        await harness.takeAway();
        final roots = await source.roots();
        expect(roots.map((r) => r.id), isNot(contains(harness.walked)));
        expect(source.accessOf(harness.walked), FileRootAccess.gone);
        expect(changes, greaterThan(0));
        expect(rootChanges, greaterThan(0));
        await expectLater(
          page(),
          throwsA(
            isA<FileRootUnavailable>().having(
              (e) => e.access,
              'access',
              FileRootAccess.gone,
            ),
          ),
        );
      });

      test('an unknown root is gone', () async {
        const unknown = FileRootId('unknown');
        await source.roots();
        expect(source.accessOf(unknown), FileRootAccess.gone);
        await expectLater(
          source.page(unknown, FolderPath.top, offset: 0, limit: 1),
          throwsA(isA<FileRootUnavailable>()),
        );
      });

      test('a root that needs a grant lists nothing until it is asked for, '
          'and the grant is a change', () async {
        final withhold = harness.withholdAccess;
        if (withhold == null) return;
        await source.roots();
        await withhold();
        await source.roots();
        expect(source.accessOf(harness.walked), FileRootAccess.needsGrant);
        await expectLater(page(), throwsA(isA<FileRootUnavailable>()));
        var changes = 0;
        source.changesOf(harness.walked).addListener(() => changes++);
        expect(
          await source.requestAccess(harness.walked),
          FileRootAccess.available,
        );
        expect(source.accessOf(harness.walked), FileRootAccess.available);
        expect(changes, greaterThan(0));
        expect((await page()).entries, isNotEmpty);
      });

      test('asking for an access that is there changes nothing', () async {
        await source.roots();
        var changes = 0;
        source.changesOf(harness.walked).addListener(() => changes++);
        expect(
          await source.requestAccess(harness.walked),
          FileRootAccess.available,
        );
        expect(changes, 0);
      });

      test('a root that is not walked has no level', () async {
        final entry = harness.entry;
        if (entry == null) return;
        await source.roots();
        expect(source.accessOf(entry), FileRootAccess.available);
        await expectLater(
          source.page(entry, FolderPath.top, offset: 0, limit: 1),
          throwsUnsupportedError,
        );
      });
    });
  }
}

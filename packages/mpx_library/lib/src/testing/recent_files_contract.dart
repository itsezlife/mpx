import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_library/src/files/file_cursor.dart';
import 'package:mpx_library/src/files/file_sort.dart';
import 'package:mpx_library/src/files/recent_files.dart';
import 'package:mpx_library/src/intake/file_intake.dart';

/// What a [RecentFiles] contract run needs.
final class RecentFilesHarness {
  /// Creates a harness over [files].
  const RecentFilesHarness({
    required this.files,
    required this.arrangeNothing,
    required this.arrangeFailure,
  });

  /// The source under test, fresh for each test, holding five files whose
  /// names and modification times all differ and order them differently.
  final RecentFiles files;

  /// Leaves the source without a file.
  final Future<void> Function() arrangeNothing;

  /// Makes the next first page fail.
  final Future<void> Function() arrangeFailure;
}

/// The contract every [RecentFiles] meets; see its documentation.
abstract final class RecentFilesContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(Future<RecentFilesHarness> Function() create) {
    group('RecentFiles contract', () {
      late RecentFilesHarness harness;

      setUp(() async => harness = await create());

      Future<List<RecentFilesOutcome$Page>> readAll(FileSort sort) async {
        final pages = <RecentFilesOutcome$Page>[];
        FileCursor? cursor;
        do {
          final page =
              await harness.files.page(cursor: cursor, limit: 2, sort: sort)
                  as RecentFilesOutcome$Page;
          expect(page.files, isNotEmpty);
          expect(page.files.length, lessThanOrEqualTo(2));
          pages.add(page);
          cursor = page.next;
        } while (cursor != null);
        return pages;
      }

      for (final sort in FileSort.values) {
        test('pages by ${sort.name} give every file once, in the order the '
            'pages state', () async {
          final pages = await readAll(sort);
          final files = <IntakeFile>[for (final page in pages) ...page.files];
          expect(files, hasLength(5));
          expect(files.toSet(), hasLength(5));
          final orders = {for (final page in pages) page.order};
          expect(orders, hasLength(1), reason: 'one order for one reading');
          expect(orders.single, anyOf(isNull, sort));
          if (orders.single != null) expect(files, sort.sorted(files));
        });
      }

      test('without a file the outcome is nothing', () async {
        await harness.arrangeNothing();
        expect(
          await harness.files.page(limit: 2),
          const RecentFilesOutcome.nothing(),
        );
      });

      test('a failure is an outcome, not an exception', () async {
        await harness.arrangeFailure();
        expect(
          await harness.files.page(limit: 2),
          isA<RecentFilesOutcome$Failed>(),
        );
      });

      test('a limit that is not positive is refused', () async {
        await expectLater(harness.files.page(limit: 0), throwsArgumentError);
      });
    });
  }
}

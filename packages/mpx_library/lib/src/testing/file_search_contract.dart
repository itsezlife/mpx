import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_library/src/files/file_cursor.dart';
import 'package:mpx_library/src/files/file_search.dart';
import 'package:mpx_library/src/intake/file_intake.dart';

/// What a [FileSearchSource] contract run needs.
final class FileSearchHarness {
  /// Creates a harness over [source].
  const FileSearchHarness({
    required this.source,
    required this.found,
    required this.unknown,
    required this.arrangeFailure,
  });

  /// The source under test, fresh for each test.
  final FileSearchSource source;

  /// A query that finds files over more than one page.
  final FileSearchQuery found;

  /// A query that finds nothing.
  final FileSearchQuery unknown;

  /// Makes the next search fail.
  final Future<void> Function() arrangeFailure;
}

/// The contract every [FileSearchSource] meets; see its documentation.
abstract final class FileSearchContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(Future<FileSearchHarness> Function() create) {
    group('FileSearchSource contract', () {
      late FileSearchHarness harness;

      setUp(() async => harness = await create());

      test('pages give every file once, in sections that hold files', () async {
        final files = <IntakeFile>[];
        FileCursor? cursor;
        var pages = 0;
        do {
          final page =
              await harness.source.search(harness.found, cursor: cursor)
                  as FileSearchOutcome$Page;
          expect(page.sections, isNotEmpty);
          for (final section in page.sections) {
            expect(section.header, isNotEmpty);
            expect(section.files, isNotEmpty);
            files.addAll(section.files);
          }
          pages++;
          cursor = page.next;
        } while (cursor != null);
        expect(pages, greaterThan(1));
        expect(files.toSet(), hasLength(files.length));
      });

      test('a query without a match gives nothing', () async {
        expect(
          await harness.source.search(harness.unknown),
          const FileSearchOutcome.nothing(),
        );
      });

      test('a failure is an outcome, not an exception', () async {
        await harness.arrangeFailure();
        expect(
          await harness.source.search(harness.found),
          isA<FileSearchOutcome$Failed>(),
        );
      });
    });
  }
}

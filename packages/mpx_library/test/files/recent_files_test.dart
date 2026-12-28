import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';

IntakeFile _file(String name, int day) => IntakeFile(
  source: IntakeSource.path('/$name'),
  name: name,
  size: 1,
  modified: DateTime.utc(2026, 1, day),
);

final _files = [
  _file('b.txt', 5),
  _file('E.txt', 4),
  _file('a.txt', 3),
  _file('d.txt', 2),
  _file('C.txt', 1),
];

final class _Throwing implements RecentFiles {
  @override
  RecentFilesKind get kind => RecentFilesKind.sent;

  @override
  Future<RecentFilesOutcome> page({
    required int limit,
    FileCursor? cursor,
    FileSort sort = FileSort.date,
  }) async => throw StateError('secret');
}

void main() {
  for (final appliesSort in [true, false]) {
    group('FakeRecentFiles, applies the sort: $appliesSort', () {
      RecentFilesContract.run(() async {
        final fake = FakeRecentFiles(files: _files, appliesSort: appliesSort);
        return RecentFilesHarness(
          files: fake,
          arrangeNothing: () async => fake.files = const [],
          arrangeFailure: () async => fake.failure = 'offline',
        );
      });
    });
  }

  test('a page in an order of its own is sorted by the reader', () {
    final page = RecentFilesOutcome$Page(_files, next: const FileCursor('2'));
    final sorted = page.sortedBy(FileSort.name);
    expect(sorted.files.map((f) => f.name), [
      'a.txt',
      'b.txt',
      'C.txt',
      'd.txt',
      'E.txt',
    ]);
    expect(sorted.order, FileSort.name);
    expect(sorted.next, page.next);
    expect(sorted.sortedBy(FileSort.name), same(sorted));
  });

  group('the fallback', () {
    late FakeRecentFiles local;
    late FakeRecentFiles sent;
    late RecentFilesFallback fallback;

    setUp(() {
      local = FakeRecentFiles();
      sent = FakeRecentFiles(kind: RecentFilesKind.sent);
      fallback = RecentFilesFallback([local, sent]);
    });

    test('takes the first source that has files and asks no '
        'further', () async {
      local.files = _files;
      final choice = await fallback.first(limit: 10);
      expect(choice.source, same(local));
      expect((choice.outcome as RecentFilesOutcome$Page).files, hasLength(5));
      expect(sent.requests, isEmpty);
    });

    test('local empty, then sent', () async {
      sent.files = _files;
      final choice = await fallback.first(limit: 10);
      expect(choice.source, same(sent));
      expect(choice.outcome, isA<RecentFilesOutcome$Page>());
    });

    test('local failed, then sent', () async {
      local.failure = 'errno.5';
      sent.files = _files;
      expect((await fallback.first(limit: 10)).source, same(sent));
    });

    test('both empty is nothing, from no source', () async {
      final choice = await fallback.first(limit: 10);
      expect(choice.source, isNull);
      expect(choice.outcome, const RecentFilesOutcome.nothing());
    });

    test('a failure is told when no source has files', () async {
      local.failure = 'errno.5';
      final choice = await fallback.first(limit: 10);
      expect(choice.source, same(local));
      expect(choice.outcome, const RecentFilesOutcome.failed(code: 'errno.5'));
    });

    test('a source that throws counts as failed, and the event leaves its '
        'message out', () async {
      final diagnostics = RecordingDiagnostics.install();
      sent.files = _files;
      final choice = await RecentFilesFallback([
        _Throwing(),
        sent,
      ]).first(limit: 10);
      expect(choice.source, same(sent));
      expect(diagnostics.whereOp(FilesOp.recentsFailed), [
        isMpxEvent(
          level: MpxEventLevel.warning,
          fields: {'kind': 'sent', 'code': 'threw'},
        ),
      ]);
      expect('${diagnostics.events}', isNot(contains('secret')));
    });

    test('passes the sort on and reports the choice', () async {
      final diagnostics = RecordingDiagnostics.install();
      sent.files = _files;
      await fallback.first(limit: 2, sort: FileSort.name);
      expect(sent.requests.single.sort, FileSort.name);
      expect(diagnostics.whereOp(FilesOp.recentsListed), [
        isMpxEvent(
          level: MpxEventLevel.debug,
          fields: {'kind': 'local', 'count': 0, 'more': false},
        ),
        isMpxEvent(
          level: MpxEventLevel.debug,
          fields: {'kind': 'sent', 'count': 2, 'more': true},
        ),
      ]);
      expect(diagnostics.whereOp(FilesOp.recentsChosen), [
        isMpxEvent(
          level: MpxEventLevel.debug,
          fields: {'sources': 2, 'index': 1, 'result': 'page'},
        ),
      ]);
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';

IntakeFile _file(String name) =>
    IntakeFile(source: IntakeSource.path('/$name'), name: name, size: 1);

void main() {
  FileSearchContract.run(() async {
    final fake = FakeFileSearchSource(
      sections: [
        FileSearchSection('March', [_file('a.txt'), _file('b.txt')]),
        FileSearchSection('May', [_file('c.txt'), _file('d.pdf')]),
      ],
      pageSize: 2,
    );
    return FileSearchHarness(
      source: fake,
      found: FileSearchQuery('txt'),
      unknown: FileSearchQuery('zip'),
      arrangeFailure: () async => fake.failure = 'offline',
    );
  });

  test('a section cut by a page goes on under its header', () async {
    final fake = FakeFileSearchSource(
      sections: [
        FileSearchSection('March', [_file('1.txt'), _file('2.txt')]),
        FileSearchSection('May', [_file('3.txt')]),
      ],
      pageSize: 1,
    );
    final query = FileSearchQuery('txt');
    final first = await fake.search(query) as FileSearchOutcome$Page;
    final second =
        await fake.search(query, cursor: first.next) as FileSearchOutcome$Page;
    expect(first.sections.single.header, 'March');
    expect(second.sections.single.header, 'March');
    expect(second.sections.single.files.single.name, '2.txt');
    expect(fake.requests.map((r) => r.cursor), [null, first.next]);
  });

  test('a query is the same whatever spaces are around it', () {
    expect(FileSearchQuery('  report '), FileSearchQuery('report'));
    expect(FileSearchQuery('report'), isNot(FileSearchQuery('Report')));
    expect(FileSearchQuery('   ').isEmpty, isTrue);
  });

  group('the matcher', () {
    for (final (query, name, matches) in [
      // Case and place.
      ('report', 'Report.pdf', true),
      ('REPORT', 'annual report.pdf', true),
      ('.pdf', 'Report.PDF', true),
      ('port', 'Report.pdf', true),
      ('ОТЧЁТ', 'отчёт.pdf', true),
      // Transliterated, a Cyrillic name by Latin letters.
      ('privet', 'Привет.txt', true),
      ('otchet', 'Отчет за май.xls', true),
      ('schet', 'Счет.pdf', true),
      ('vypiska', 'Выписка.pdf', true),
      ('zhurnal', 'ЖУРНАЛ.doc', true),
      ('kyiv', 'Київ.jpg', true),
      // And a Latin name by Cyrillic letters.
      ('привет', 'privet.txt', true),
      ('выписка', 'Vypiska_2026.pdf', true),
      ('репорт', 'report.txt', true),
      ('юля', 'yulya.jpg', true),
      // No match.
      ('report', 'invoice.pdf', false),
      ('привет', 'poka.txt', false),
      ('privet', 'Пока.txt', false),
      ('my', 'mi.txt', false),
      // A sign with no letter of its own finds only itself.
      ('ь', 'invoice.pdf', false),
      ('ь', 'Счетоводь.pdf', true),
    ]) {
      test('"$query" ${matches ? 'finds' : 'does not find'} "$name"', () {
        final matcher = FileNameMatcher(FileSearchQuery(query));
        expect(matcher.matches(FileEntry.file(_file(name))), matches);
      });
    }

    test('folders never match', () {
      expect(
        FileNameMatcher(FileSearchQuery('report')).matches(
          const FileEntry.folder(name: 'report', path: FolderPath('report')),
        ),
        isFalse,
      );
    });

    test('filters entries to the files that match, in their order', () {
      final entries = [
        const FileEntry.folder(name: 'txt', path: FolderPath('txt')),
        FileEntry.file(_file('b.txt')),
        FileEntry.file(_file('c.pdf')),
        FileEntry.file(_file('a.txt')),
      ];
      expect(FileNameMatcher(FileSearchQuery('TXT')).filter(entries), [
        _file('b.txt'),
        _file('a.txt'),
      ]);
    });
  });
}

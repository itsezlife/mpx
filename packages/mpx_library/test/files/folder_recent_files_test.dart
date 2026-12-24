import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/src/files/folder_recent_files.dart';
import 'package:mpx_library/testing.dart';

import 'file_tree.dart';

Directory _downloads() {
  final folder = Directory.systemTemp.createTempSync('mpx_recent');
  addTearDown(() {
    if (folder.existsSync()) folder.deleteSync(recursive: true);
  });
  for (final (index, name) in ['C', 'd', 'a', 'E', 'b'].indexed) {
    writeFile(folder, '$name.txt', day: index + 1);
  }
  return folder;
}

void main() {
  RecentFilesContract.run(() async {
    final folder = _downloads();
    var folders = [folder.path];
    return RecentFilesHarness(
      files: FolderRecentFiles(() async => folders),
      arrangeNothing: () async {
        for (final file in folder.listSync()) {
          file.deleteSync();
        }
      },
      // A file is no folder: listing it fails as a broken folder does.
      arrangeFailure: () async => folders = ['${folder.path}/a.txt'],
    );
  });

  Future<List<String>> names(
    RecentFiles files, {
    FileSort sort = FileSort.date,
  }) async => [
    for (final file
        in (await files.page(limit: 100, sort: sort) as RecentFilesOutcome$Page)
            .files)
      file.name,
  ];

  test('the newest first, without what is in sub-folders and without hidden '
      'files', () async {
    final folder = _downloads();
    Directory('${folder.path}/inner').createSync();
    writeFile(folder, 'inner/deep.txt', day: 20);
    writeFile(folder, '.nomedia', day: 21);
    final files = FolderRecentFiles(() async => [folder.path]);
    expect(files.kind, RecentFilesKind.local);
    expect(await names(files), ['b.txt', 'E.txt', 'a.txt', 'd.txt', 'C.txt']);
  });

  test('a folder that breaks is reported with its error and stack, never its '
      'path', () async {
    final diagnostics = RecordingDiagnostics.install();
    final files = FolderRecentFiles(() async => ['${_downloads().path}/a.txt']);
    expect(await files.page(limit: 5), isA<RecentFilesOutcome$Failed>());
    final event = diagnostics.whereOp(FilesOp.recentsFailed).single;
    expect('${event.error}', startsWith('FileSystemException'));
    expect(event.stackTrace, isNotNull);
    expect('${diagnostics.events}', isNot(contains('a.txt')));
  });

  test('several folders come as one list, a folder named twice once', () async {
    final downloads = _downloads();
    final more = _downloads();
    writeFile(more, 'new.txt', day: 20);
    final files = FolderRecentFiles(
      () async => [downloads.path, more.path, downloads.path],
    );
    final all = await names(files);
    expect(all, hasLength(11));
    expect(all.first, 'new.txt');
  });

  test('a folder that is not there leaves the others', () async {
    final folder = _downloads();
    final gone = '${folder.path}/gone';
    expect(
      await names(FolderRecentFiles(() async => [gone, folder.path])),
      hasLength(5),
    );
    expect(
      await FolderRecentFiles(() async => [gone]).page(limit: 5),
      const RecentFilesOutcome.nothing(),
    );
  });

  test('a file added while the list is paged moves nothing', () async {
    final folder = _downloads();
    final files = FolderRecentFiles(() async => [folder.path]);
    final first = await files.page(limit: 3) as RecentFilesOutcome$Page;
    writeFile(folder, 'new.txt', day: 20);
    final next =
        await files.page(limit: 3, cursor: first.next)
            as RecentFilesOutcome$Page;
    expect(next.files.map((f) => f.name), ['d.txt', 'C.txt']);
    expect(next.next, isNull);
  });
}

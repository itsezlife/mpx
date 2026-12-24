import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';

import 'file_tree.dart';

const _id = FileRootId('projects');

void main() {
  FileSourceContract.run(() async {
    final tree = contractTree();
    final source = DirectoryFileSource(id: _id, path: tree.path);
    return FileSourceHarness(
      source: source,
      walked: _id,
      takeAway: () async {
        tree.deleteSync(recursive: true);
        await source.roots();
      },
    );
  });

  test('a file entry is the intake file of the path', () async {
    final tree = contractTree();
    final source = DirectoryFileSource(id: _id, path: tree.path);
    addTearDown(source.dispose);
    await source.roots();
    final page = await source.page(
      _id,
      const FolderPath('Alpha'),
      offset: 0,
      limit: 10,
    );
    final file = (page.entries.single as FileEntry$File).file;
    expect(file.source, IntakeSource.path('${tree.path}/Alpha/inner.txt'));
    expect(file.size, 3);
    expect(file.modified!.isAtSameMomentAs(DateTime.utc(2026)), isTrue);
  });

  test('a file added while the level is paged joins at the next first '
      'page', () async {
    final tree = contractTree();
    final source = DirectoryFileSource(id: _id, path: tree.path);
    addTearDown(source.dispose);
    await source.roots();
    Future<FileLevelPage> page(int offset) =>
        source.page(_id, FolderPath.top, offset: offset, limit: 3);
    await page(0);
    writeFile(tree, 'AA.txt', day: 5);
    expect((await page(3)).entries.map((e) => e.name), ['b.txt', 'c.txt']);
    expect((await page(0)).total, 6);
  });

  test('a page finds the folder gone and says so', () async {
    final tree = contractTree();
    final source = DirectoryFileSource(id: _id, path: tree.path);
    addTearDown(source.dispose);
    await source.roots();
    var changes = 0;
    source.changesOf(_id).addListener(() => changes++);
    tree.deleteSync(recursive: true);
    await expectLater(
      source.page(_id, FolderPath.top, offset: 0, limit: 3),
      throwsA(isA<FileRootUnavailable>()),
    );
    expect(source.accessOf(_id), FileRootAccess.gone);
    expect(changes, 1);
  });

  test('a listing that failed is reported with the error and its stack, never '
      'its path', () async {
    final diagnostics = RecordingDiagnostics.install();
    final tree = contractTree();
    final source = DirectoryFileSource(id: _id, path: tree.path);
    addTearDown(source.dispose);
    await source.roots();
    await expectLater(
      source.page(_id, const FolderPath('Nowhere'), offset: 0, limit: 3),
      throwsA(isA<FileLevelUnreadable>()),
    );
    final event = diagnostics.whereOp(FilesOp.levelFailed).single;
    expect('${event.error}', startsWith('PathNotFoundException'));
    expect(event.stackTrace, isNotNull);
    expect('${diagnostics.events}', isNot(contains('Nowhere')));
  });

  test('a path that leaves the root is not a level', () async {
    final tree = contractTree();
    final source = DirectoryFileSource(id: _id, path: '${tree.path}/Alpha');
    addTearDown(source.dispose);
    await source.roots();
    for (final path in ['..', 'x/../..', '/etc']) {
      await expectLater(
        source.page(_id, FolderPath(path), offset: 0, limit: 3),
        throwsA(isA<FileLevelUnreadable>()),
        reason: path,
      );
    }
  });

  test('an entry whose file cannot be read is left out', () async {
    final tree = contractTree();
    Link('${tree.path}/broken.txt').createSync('${tree.path}/nothing');
    final source = DirectoryFileSource(id: _id, path: tree.path);
    addTearDown(source.dispose);
    await source.roots();
    final page = await source.page(_id, FolderPath.top, offset: 0, limit: 9);
    expect(page.total, 5);
  });
}

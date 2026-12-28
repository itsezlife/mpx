import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';

const _storage = FileRoot(
  id: FileRootId('storage'),
  kind: FileRootKind.deviceStorage,
  reach: FileReach.walked(),
);
const _gallery = FileRoot(
  id: FileRootId('gallery'),
  kind: FileRootKind.gallery,
  reach: FileReach.mediaLibrary(),
);

IntakeFile _file(String name, int day) => IntakeFile(
  source: IntakeSource.path('/$name'),
  name: name,
  size: 1,
  modified: DateTime.utc(2026, 1, day),
);

FakeFileSource _fake() => FakeFileSource()
  ..addRoot(_storage)
  ..addRoot(_gallery)
  ..setLevel(_storage.id, FolderPath.top, [
    FileEntry.file(_file('c.txt', 2)),
    const FileEntry.folder(name: 'beta', path: FolderPath('beta')),
    FileEntry.file(_file('.hidden', 9)),
    FileEntry.file(_file('A.txt', 1)),
    const FileEntry.folder(name: '.cache', path: FolderPath('.cache')),
    const FileEntry.folder(name: 'Alpha', path: FolderPath('Alpha')),
    FileEntry.file(_file('b.txt', 3)),
  ])
  ..setLevel(_storage.id, const FolderPath('Alpha'), [
    FileEntry.file(_file('inner.txt', 1)),
  ]);

FileSourceHarness _harness(FakeFileSource fake, FileSource source) =>
    FileSourceHarness(
      source: source,
      walked: _storage.id,
      entry: _gallery.id,
      takeAway: () async => fake.removeRoot(_storage.id),
      withholdAccess: () async =>
          fake.setAccess(_storage.id, FileRootAccess.needsGrant),
    );

void main() {
  group('FakeFileSource', () {
    FileSourceContract.run(() async {
      final fake = _fake();
      return _harness(fake, fake);
    });
  });

  group('CombinedFileSource', () {
    FileSourceContract.run(() async {
      final fake = _fake();
      final host = FakeFileSource()
        ..addRoot(
          const FileRoot(
            id: FileRootId('host'),
            kind: FileRootKind.host,
            reach: FileReach.walked(),
            name: 'Projects',
          ),
        );
      return _harness(fake, CombinedFileSource([host, fake]));
    });

    test('offers the roots in the order of its sources, the first of an id '
        'winning', () async {
      const other = FileRoot(
        id: FileRootId('gallery'),
        kind: FileRootKind.host,
        reach: FileReach.walked(),
      );
      const own = FileRoot(
        id: FileRootId('own'),
        kind: FileRootKind.host,
        reach: FileReach.walked(),
      );
      final source = CombinedFileSource([
        _fake(),
        FakeFileSource()
          ..addRoot(other)
          ..addRoot(own),
      ]);
      addTearDown(source.dispose);
      expect(await source.roots(), [_storage, _gallery, own]);
    });
  });

  test('events carry root ids, counts and codes, never a name', () async {
    final diagnostics = RecordingDiagnostics.install();
    final source = _fake();
    addTearDown(source.dispose);
    await source.roots();
    await source.page(_storage.id, FolderPath.top, offset: 0, limit: 10);
    await expectLater(
      source.page(
        _storage.id,
        const FolderPath('secret'),
        offset: 0,
        limit: 10,
      ),
      throwsA(isA<FileLevelUnreadable>()),
    );
    source.removeRoot(_storage.id);

    expect(diagnostics.whereOp(FilesOp.rootsListed), [
      isMpxEvent(level: MpxEventLevel.debug, fields: {'roots': 2, 'walked': 1}),
    ]);
    expect(diagnostics.whereOp(FilesOp.levelListed), [
      isMpxEvent(
        level: MpxEventLevel.debug,
        fields: {'root': 'storage', 'offset': 0, 'count': 5, 'total': 5},
      ),
    ]);
    expect(diagnostics.whereOp(FilesOp.levelFailed), [
      isMpxEvent(
        level: MpxEventLevel.warning,
        fields: {'root': 'storage', 'reason': 'unreadable', 'code': 'missing'},
      ),
    ]);
    expect(diagnostics.whereOp(FilesOp.rootChanged), [
      isMpxEvent(
        level: MpxEventLevel.info,
        fields: {'root': 'storage', 'access': 'gone'},
      ),
    ]);
    expect('${diagnostics.events}', isNot(contains('secret')));
  });
}

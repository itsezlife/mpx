import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/mpx_ui.dart';
import 'package:mpx_ui/testing.dart';

FilePick _file(String name, {int size = 10, String? mimeType, int? day}) =>
    FilePick.file(
      IntakeFile(
        source: IntakeSource.path('/$name'),
        name: name,
        size: size,
        mimeType: mimeType,
        modified: day == null ? null : DateTime.utc(2026, 1, day),
      ),
    );

FilePick _asset(
  String id, {
  LibraryAssetKind kind = LibraryAssetKind.photo,
  int? byteSize,
}) => FilePick.asset(
  LibraryAsset(id: LibraryAssetId(id), kind: kind, byteSize: byteSize),
);

/// A reason only a host has.
enum _Reason { locked, secret }

void main() {
  FileBrowserSelectionContract.run(
    () => FileBrowserSelectionHarness(
      selection: OrderedFileSelection(
        gate: (pick) => pick == _file('no.txt')
            ? const FileRefusal.host(_Reason.locked)
            : null,
      ),
      picks: [_file('a.txt'), _asset('1'), _file('b.txt')],
      refused: (_file('no.txt'), const FileRefusal.host(_Reason.locked)),
    ),
  );

  group('a pick', () {
    test('is the same file whatever is known about it', () {
      expect(_file('a.txt', day: 1), _file('a.txt', size: 20, day: 2));
      expect(_file('a.txt'), isNot(_file('b.txt')));
    });

    test('of the library is its asset', () {
      expect(_asset('1', byteSize: 5), _asset('1'));
      expect(_asset('1'), isNot(_asset('2')));
    });
  });

  group('a refusal', () {
    test('carries the host\'s own reason, and equals one of the same', () {
      const refusal = FileRefusal.host(_Reason.locked);
      expect(refusal, isNot(const FileRefusal.host(_Reason.secret)));
      expect(switch (refusal) {
        FileRefusal$Host(:final reason) => reason,
        _ => null,
      }, _Reason.locked);
      // ignore: prefer_const_constructors
      expect(FileRefusal.cap(), const FileRefusal.cap());
      expect(const FileRefusal.cap(), isNot(const FileRefusal.empty()));
      expect('$refusal', isNot(contains('locked')));
    });

    test('of a gate reaches the host as the gate gave it', () {
      final selection = OrderedFileSelection(
        gate: (pick) => const FileRefusal.host(_Reason.locked),
      );
      expect(
        selection.toggle(_file('a')),
        isA<FileToggle$Refused>().having(
          (toggle) => toggle.reason,
          'reason',
          const FileRefusal.host(_Reason.locked),
        ),
      );
    });
  });

  group('OrderedFileSelection', () {
    test('refuses in order: the gate, empty, too large, full', () {
      final selection = OrderedFileSelection(
        cap: 1,
        maxBytes: 100,
        gate: (pick) =>
            pick.name == 'locked' ? const FileRefusal.unreadable() : null,
      );
      expect(
        selection.refusalOf(_file('empty', size: 0)),
        const FileRefusal.empty(),
      );
      expect(
        selection.refusalOf(_file('big', size: 101)),
        const FileRefusal.tooLarge(),
      );
      expect(selection.refusalOf(_file('edge', size: 100)), isNull);
      selection.toggle(_file('a'));
      expect(
        selection.refusalOf(_file('locked', size: 0)),
        const FileRefusal.unreadable(),
      );
      expect(
        selection.refusalOf(_file('empty', size: 0)),
        const FileRefusal.empty(),
      );
      expect(
        selection.refusalOf(_file('big', size: 101)),
        const FileRefusal.tooLarge(),
      );
      expect(selection.refusalOf(_file('b')), const FileRefusal.cap());
      expect(selection.refusalOf(_file('a')), isNull);
    });

    test('takes an asset whose size is not known', () {
      final selection = OrderedFileSelection(maxBytes: 100);
      expect(selection.refusalOf(_asset('1')), isNull);
      expect(
        selection.refusalOf(_asset('2', byteSize: 101)),
        const FileRefusal.tooLarge(),
      );
    });

    test('clear lets everything go, telling once', () {
      final selection = OrderedFileSelection()
        ..toggle(_file('a'))
        ..toggle(_file('b'));
      var told = 0;
      selection
        ..addListener(() => told++)
        ..clear()
        ..clear();
      expect(selection.isEmpty, isTrue);
      expect(told, 1);
    });
  });

  group('FileFilter', () {
    final picks = {
      'a.PNG': _file('a.PNG'),
      'scan.tiff': _file('scan.tiff'),
      'typed': _file('typed', mimeType: 'image/png'),
      'generic.jpg': _file('generic.jpg', mimeType: 'application/octet-stream'),
      'song.mp3': _file('song.mp3'),
      'clip.mp4': _file('clip.mp4'),
      'doc.pdf': _file('doc.pdf'),
      'photo': _asset('1'),
      'video': _asset('2', kind: LibraryAssetKind.video),
    };
    Set<String> takenBy(FileFilter filter) => {
      for (final MapEntry(:key, :value) in picks.entries)
        if (filter.takes(value)) key,
    };

    test('takes what it names', () {
      expect(takenBy(const FileFilter.any()), picks.keys.toSet());
      expect(takenBy(const FileFilter.images()), {
        'a.PNG',
        'scan.tiff',
        'typed',
        'generic.jpg',
        'photo',
      });
      expect(takenBy(const FileFilter.audio()), {'song.mp3'});
      expect(takenBy(FileFilter.where((pick) => pick.name == 'doc.pdf')), {
        'doc.pdf',
      });
    });

    test('opens the system picker on what it can name there', () {
      expect(const FileFilter.images().intake, IntakeFilter.images);
      expect(const FileFilter.any().intake, IntakeFilter.allFiles);
      expect(const FileFilter.audio().intake, IntakeFilter.allFiles);
      expect(FileFilter.where((_) => true).intake, IntakeFilter.allFiles);
    });
  });
}

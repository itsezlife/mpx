import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';

/// Longer than any preset's level change.
const Duration settled = Duration(milliseconds: 550);

/// A file called [name], modified on [day] of a month.
IntakeFile fileNamed(String name, {int size = 10, int day = 1}) => IntakeFile(
  source: IntakeSource.path('/$name'),
  name: name,
  size: size,
  modified: DateTime.utc(2026, 1, day),
);

/// The names of [files].
List<String> namesOf(Iterable<IntakeFile> files) => [
  for (final file in files) file.name,
];

const FileRoot card = FileRoot(
  id: FileRootId('card'),
  kind: FileRootKind.removableStorage,
  reach: FileReach.walked(),
  name: 'Card',
);

const FileRoot gallery = FileRoot(
  id: FileRootId('gallery'),
  kind: FileRootKind.gallery,
  reach: FileReach.mediaLibrary(),
);

const FileRoot systemFiles = FileRoot(
  id: FileRootId('system'),
  kind: FileRootKind.systemFiles,
  reach: FileReach.systemPicker(),
);

const FileEntry$Folder docs = FileEntry$Folder(
  name: 'Docs',
  path: FolderPath('Docs'),
);

const FileEntry$Folder deep = FileEntry$Folder(
  name: 'Deep',
  path: FolderPath('Docs/Deep'),
);

/// A browser over fakes: [card] holding `Docs` (holding `Deep` and
/// `report.pdf`) and `notes.txt`, the gallery and the system picker.
final class BrowserHarness {
  BrowserHarness() {
    source
      ..addRoot(card)
      ..addRoot(gallery)
      ..addRoot(systemFiles)
      ..setLevel(card.id, FolderPath.top, [
        docs,
        FileEntry.file(fileNamed('notes.txt')),
      ])
      ..setLevel(card.id, docs.path, [
        deep,
        FileEntry.file(fileNamed('report.pdf')),
      ])
      ..setLevel(card.id, deep.path, [FileEntry.file(fileNamed('deep.txt'))]);
  }

  final FakeFileSource source = FakeFileSource();
  final FakeFileIntake intake = FakeFileIntake();

  /// Takes the place of [intake].
  FileIntake? otherIntake;
  List<RecentFiles> recents = [];
  FileSearchSource? search;
  FileBrowserSelection selection = OrderedFileSelection();
  FileBrowserPolicy policy = FileBrowserPolicy.$Android;

  /// The look that goes with [policy].
  FileBrowserStyle get style => switch (policy.searchPlacement) {
    FileSearchPlacement.header => FileBrowserStyle.$Android,
    FileSearchPlacement.bottom => FileBrowserStyle.$IOS,
  };
  FileFilter filter = const FileFilter.any();
  bool singleSelect = false;
  bool Function(FileRoot root)? offersRoot;
  int pageSize = 60;

  final List<FileBrowserEvent> events = [];
  late FileBrowserController controller;

  /// The events of one kind.
  List<T> eventsOf<T extends FileBrowserEvent>() =>
      events.whereType<T>().toList();

  /// Runs [body] over a started browser in fake time. A future the browser
  /// waits for from the start is made in [arrange], so fake time runs it.
  void run(void Function(FakeAsync time) body, {void Function()? arrange}) =>
      fakeAsync((time) {
        arrange?.call();
        controller = FileBrowserController(
          source: source,
          intake: otherIntake ?? intake,
          selection: selection,
          recents: recents,
          search: search,
          policy: policy,
          filter: filter,
          singleSelect: singleSelect,
          offersRoot: offersRoot,
          pageSize: pageSize,
          onEvent: events.add,
        );
        time.flushMicrotasks();
        body(time);
        controller.dispose();
        time.flushMicrotasks();
        expect(time.pendingTimers, isEmpty, reason: 'a timer outlived dispose');
      });

  /// Opens [root] and lets the change end.
  void open(FakeAsync time, [FileRoot root = card]) {
    controller.open(root);
    time.elapse(settled);
  }

  /// Enters [folder] and lets the change end.
  void enter(FakeAsync time, FileEntry$Folder folder) {
    controller.enter(folder);
    time.elapse(settled);
  }

  /// The shown folder.
  FileBrowserLevel$Folder get folder =>
      controller.level as FileBrowserLevel$Folder;

  /// The names of the shown folder's entries.
  List<String> get shown => [
    for (final entry in (folder.phase.value as FileLevelPhase$Ready).entries)
      entry.name,
  ];
}

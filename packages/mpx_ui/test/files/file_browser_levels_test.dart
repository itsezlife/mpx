import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';

import 'file_browser_harness.dart';

final class _Unruly extends Fake implements FileSource {
  _Unruly({this.rootsThrow = false});

  final bool rootsThrow;
  final FakeFileSource _inner = FakeFileSource()..addRoot(card);

  @override
  Future<FileLevelPage> page(
    FileRootId root,
    FolderPath path, {
    required int offset,
    required int limit,
    FileSort sort = FileSort.name,
  }) async => throw StateError('/secret/path');

  @override
  Future<List<FileRoot>> roots() async =>
      rootsThrow ? throw StateError('/secret/path') : await _inner.roots();
  @override
  FileRootAccess accessOf(FileRootId root) => _inner.accessOf(root);
  @override
  Listenable get rootsChanged => _inner.rootsChanged;
  @override
  Listenable changesOf(FileRootId root) => _inner.changesOf(root);
}

const FileRoot _usb = FileRoot(
  id: FileRootId('usb'),
  kind: FileRootKind.removableStorage,
  reach: FileReach.walked(),
  name: 'Drive',
);

void main() {
  late BrowserHarness harness;
  setUp(() => harness = BrowserHarness());

  test('it starts at the root, reads the roots and asks for nothing', () {
    harness.run((time) {
      final controller = harness.controller;
      expect(controller.level, isA<FileBrowserLevel$Root>());
      expect(controller.roots.value, [card, gallery, systemFiles]);
      expect(controller.canGoBack.value, isFalse);
      expect(harness.source.accessRequests, isEmpty);
      expect(harness.source.pageRequests, isEmpty);
    });
  });

  test('roots that come and go are listed again', () {
    harness.run((time) {
      harness.source.removeRoot(card.id);
      time.flushMicrotasks();
      expect(harness.controller.roots.value, [gallery, systemFiles]);
    });
  });

  test('levels go in and back in order, and back ends at the host', () {
    harness.run((time) {
      final controller = harness.controller;
      expect(controller.open(card), FileBrowserOutcome.enterLevel);
      expect(harness.folder.name, 'Card');
      expect(harness.folder.phase.value, isA<FileLevelPhase$Loading>());
      time.elapse(settled);
      expect(harness.shown, ['Docs', 'notes.txt']);
      expect(controller.enter(docs), FileBrowserOutcome.enterLevel);
      time.elapse(settled);
      expect(harness.folder.name, 'Docs');
      expect(harness.shown, ['Deep', 'report.pdf']);
      expect(controller.canGoBack.value, isTrue);

      expect(controller.back(), isTrue);
      time.elapse(settled);
      expect(harness.folder.name, 'Card');
      expect(controller.back(), isTrue);
      time.elapse(settled);
      expect(controller.level, isA<FileBrowserLevel$Root>());
      expect(controller.back(), isFalse);
    });
  });

  test('the gallery is a level of the same stack', () {
    harness.run((time) {
      final controller = harness.controller;
      expect(controller.open(gallery), FileBrowserOutcome.enterGallery);
      time.elapse(settled);
      expect(
        controller.level,
        isA<FileBrowserLevel$Gallery>().having((l) => l.root, 'root', gallery),
      );
      expect(harness.source.pageRequests, isEmpty);
      expect(controller.back(), isTrue);
      expect(controller.level, isA<FileBrowserLevel$Root>());
    });
  });

  test('a level keeps its scroll offset while another covers it', () {
    harness.run((time) {
      final controller = harness.controller;
      controller.level.scrollOffset = 40;
      harness.open(time);
      controller.level.scrollOffset = 320;
      harness.enter(time, docs);
      expect(controller.level.scrollOffset, 0);
      controller.back();
      time.elapse(settled);
      expect(controller.level.scrollOffset, 320);
      controller.back();
      time.elapse(settled);
      expect(controller.level.scrollOffset, 40);
    });
  });

  group('a level change', () {
    test('names both levels, for as long as the policy says', () {
      harness.run((time) {
        final controller = harness.controller;
        final root = controller.level;
        controller.open(card);
        final change = controller.change.value!;
        expect(change.from, same(root));
        expect(change.to, same(controller.level));
        expect(change.forward, isTrue);
        time.elapse(const Duration(milliseconds: 219));
        expect(controller.change.value, isNotNull);
        time.elapse(const Duration(milliseconds: 1));
        expect(controller.change.value, isNull);

        controller.back();
        expect(controller.change.value!.forward, isFalse);
        time.elapse(const Duration(milliseconds: 200));
        expect(controller.change.value, isNull);
      });
    });

    test('drops a second one: double enter, enter then back', () {
      harness.run((time) {
        final controller = harness.controller;
        harness.open(time);
        expect(controller.enter(docs), FileBrowserOutcome.enterLevel);
        for (var i = 0; i < 5; i++) {
          expect(controller.enter(docs), FileBrowserOutcome.nothing);
        }
        expect(controller.back(), isTrue, reason: 'held, not passed on');
        expect(controller.levels.value, hasLength(3));
      });
    });

    test('ends early when the skin says so', () {
      harness.run((time) {
        harness.controller
          ..open(card)
          ..settleLevelChange();
        expect(harness.controller.change.value, isNull);
        time.flushMicrotasks();
        expect(harness.controller.enter(docs), FileBrowserOutcome.enterLevel);
      });
    });
  });

  group('paging', () {
    setUp(() {
      harness
        ..pageSize = 2
        ..source.setLevel(card.id, FolderPath.top, [
          for (var i = 0; i < 5; i++)
            FileEntry.file(fileNamed('$i.txt', day: 9 - i)),
        ]);
    });

    test('a page at a time, each asked for once', () {
      harness.run((time) {
        final controller = harness.controller;
        harness.open(time);
        expect(harness.shown, ['0.txt', '1.txt']);
        controller
          ..loadMore()
          ..loadMore()
          ..loadMore();
        expect(
          harness.folder.phase.value,
          isA<FileLevelPhase$Ready>()
              .having((p) => p.loadingMore, 'loadingMore', isTrue)
              .having((p) => p.total, 'total', 5),
        );
        time.flushMicrotasks();
        expect(harness.shown, hasLength(4));
        controller.loadMore();
        time.flushMicrotasks();
        expect(harness.shown, [for (var i = 0; i < 5; i++) '$i.txt']);
        controller.loadMore();
        time.flushMicrotasks();
        expect(harness.source.pageRequests.map((r) => r.offset), [0, 2, 4]);
      });
    });

    test('a page asked for before a new reading is dropped', () {
      harness.run((time) {
        final controller = harness.controller;
        harness.open(time);
        final slow = Completer<void>();
        harness.source.hold = slow.future;
        controller.loadMore();
        harness.source.hold = null;
        controller.toggleSort();
        time.flushMicrotasks();
        slow.complete();
        time.flushMicrotasks();
        expect(harness.shown, ['0.txt', '1.txt']);
      });
    });
  });

  test('a page asked for during a new reading does not join it', () {
    final files = [for (var i = 0; i < 6; i++) fileNamed('$i.txt', day: 9 - i)];
    final recents = FakeRecentFiles(files: files);
    harness
      ..pageSize = 2
      ..recents = [recents]
      ..source.setLevel(card.id, FolderPath.top, [
        for (final file in files) FileEntry.file(file),
      ])
      ..run((time) {
        final controller = harness.controller;
        void readAgainAndPage() {
          final (first, second) = (Completer<void>(), Completer<void>());
          recents.hold = harness.source.hold = first.future;
          controller.refresh();
          recents.hold = harness.source.hold = second.future;
          controller.loadMore();
          first.complete();
          time.flushMicrotasks();
          second.complete();
          time.flushMicrotasks();
          recents.hold = harness.source.hold = null;
        }

        readAgainAndPage();
        final ready = controller.recents.value as FileRecentsPhase$Ready;
        expect(namesOf(ready.files), ['0.txt', '1.txt']);
        expect(ready.loadingMore, isFalse);
        harness.open(time);
        readAgainAndPage();
        expect(harness.shown, ['0.txt', '1.txt']);
      });
  });

  group('sort', () {
    setUp(
      () => harness.source.setLevel(card.id, FolderPath.top, [
        docs,
        FileEntry.file(fileNamed('a.txt')),
        FileEntry.file(fileNamed('b.txt', day: 2)),
      ]),
    );

    test('goes by date, then by name; the old order stays until read', () {
      harness.run((time) {
        harness.open(time);
        expect(harness.shown, ['Docs', 'b.txt', 'a.txt']);
        harness.controller.toggleSort();
        expect(harness.controller.sort.value, FileSort.name);
        expect(harness.shown, ['Docs', 'b.txt', 'a.txt']);
        time.flushMicrotasks();
        expect(harness.shown, ['Docs', 'a.txt', 'b.txt']);
      });
    });

    test('a level covered meanwhile is read again on the way back', () {
      harness.run((time) {
        harness
          ..open(time)
          ..enter(time, docs)
          ..controller.toggleSort();
        time.flushMicrotasks();
        harness.controller.back();
        time.flushMicrotasks();
        expect(harness.shown, ['Docs', 'a.txt', 'b.txt']);
      });
    });

    test('the last of a burst counts', () {
      harness.run((time) {
        harness.open(time);
        for (var i = 0; i < 5; i++) {
          harness.controller.toggleSort();
        }
        time.flushMicrotasks();
        expect(harness.controller.sort.value, FileSort.name);
        expect(harness.shown, ['Docs', 'a.txt', 'b.txt']);
      });
    });

    test('stays while a level change runs, whatever the burst', () {
      harness.run((time) {
        harness.controller.open(card);
        time.flushMicrotasks();
        final asked = harness.source.pageRequests.length;
        for (var i = 0; i < 3; i++) {
          harness.controller.toggleSort();
        }
        time.flushMicrotasks();
        expect(harness.controller.sort.value, FileSort.date);
        expect(harness.source.pageRequests, hasLength(asked));
        time.elapse(settled);
        harness.controller.toggleSort();
        expect(harness.controller.sort.value, FileSort.name);
      });
    });

    test('is not switched where the policy offers none', () {
      harness.policy = FileBrowserPolicy.$IOS;
      harness.run((time) {
        harness.controller.toggleSort();
        expect(harness.controller.sort.value, FileSort.date);
      });
    });
  });

  test(
    'a root the host does not offer is left out, also when it comes later',
    () {
      harness.offersRoot = (root) => switch (root.reach) {
        FileReach$MediaLibrary() => false,
        FileReach$Walked() || FileReach$SystemPicker() => true,
      };
      harness.run((time) {
        expect(harness.controller.roots.value, [card, systemFiles]);
        harness.source
          ..removeRoot(gallery.id)
          ..addRoot(gallery)
          ..addRoot(_usb);
        time.flushMicrotasks();
        expect(harness.controller.roots.value, [card, systemFiles, _usb]);
      });
    },
  );

  group('a level that cannot be shown', () {
    test('empty is a phase of its own', () {
      harness.source.setLevel(card.id, docs.path, const []);
      harness.run((time) {
        harness
          ..open(time)
          ..enter(time, docs);
        expect(harness.folder.phase.value, isA<FileLevelPhase$Empty>());
      });
    });

    test('a failed listing goes back once the change ends, and is told', () {
      harness.source.failLevel(card.id, docs.path, code: 'errno.13');
      harness.run((time) {
        harness.open(time);
        harness.controller.enter(docs);
        time.flushMicrotasks();
        expect(harness.folder.phase.value, isA<FileLevelPhase$Failed>());
        expect(harness.events, isEmpty);
        time.elapse(settled);
        expect(harness.folder.name, 'Card');
        expect(harness.shown, ['Docs', 'notes.txt']);
        final lost = harness.eventsOf<FileBrowserEvent$LevelLost>().single;
        expect(lost.level.name, 'Docs');
        expect(
          lost.failure,
          isA<FileLevelUnreadable>().having((f) => f.code, 'code', 'errno.13'),
        );
        time.elapse(settled);
        expect(harness.events, hasLength(1));
      });
    });

    test('a source that throws outside its contract is a failed listing, told '
        'with its error and stack and without the message', () {
      final diagnostics = RecordingDiagnostics.install();
      late FileBrowserController controller;
      final events = <FileBrowserEvent>[];
      harness.run((time) {
        controller = FileBrowserController(
          source: _Unruly(),
          intake: harness.intake,
          selection: harness.selection,
          onEvent: events.add,
        );
        time.flushMicrotasks();
        controller.open(card);
        time.elapse(settled);
        time.elapse(settled);
        expect(controller.level, isA<FileBrowserLevel$Root>());
        final lost = events.single as FileBrowserEvent$LevelLost;
        expect('${lost.failure}', isNot(contains('secret')));
        final event = diagnostics.whereOp(FilesOp.levelFailed).single;
        expect('${event.error}', 'StateError');
        expect(event.stackTrace, isNotNull);
        expect('${diagnostics.events}', isNot(contains('secret')));
        controller.dispose();
      });
    });

    test('roots that throw leave none, told with their error and stack', () {
      final diagnostics = RecordingDiagnostics.install();
      harness.run((time) {
        final controller = FileBrowserController(
          source: _Unruly(rootsThrow: true),
          intake: harness.intake,
          selection: harness.selection,
        );
        time.flushMicrotasks();
        expect(controller.roots.value, isEmpty);
        controller.dispose();
      });
      final event = diagnostics.whereOp(FilesOp.rootsFailed).single;
      expect(event.fields, {'code': 'threw.StateError'});
      expect('${event.error}', 'StateError');
      expect(event.stackTrace, isNotNull);
    });

    test('a vanished volume goes back to the root from any depth', () {
      harness.run((time) {
        harness
          ..open(time)
          ..enter(time, docs)
          ..enter(time, deep);
        harness.source.removeRoot(card.id);
        time.flushMicrotasks();
        expect(harness.controller.level, isA<FileBrowserLevel$Root>());
        expect(harness.controller.levels.value, hasLength(1));
        expect(
          harness.eventsOf<FileBrowserEvent$LevelLost>().single.failure,
          isA<FileRootUnavailable>(),
        );
        time.elapse(settled);
        expect(harness.controller.roots.value, isNot(contains(card)));
      });
    });

    test('a volume that vanishes during a change goes once it ends', () {
      harness.run((time) {
        harness.open(time);
        harness.controller.enter(docs);
        harness.source.removeRoot(card.id);
        time.flushMicrotasks();
        expect(harness.controller.levels.value, hasLength(3));
        time.elapse(settled);
        expect(harness.controller.levels.value, hasLength(1));
      });
    });

    test('a replaced tree is listed again, the covered levels on return', () {
      harness.run((time) {
        harness
          ..open(time)
          ..enter(time, docs);
        harness.source
          ..setLevel(card.id, docs.path, [FileEntry.file(fileNamed('new.txt'))])
          ..setLevel(card.id, FolderPath.top, [docs])
          ..replaceTree(card.id);
        time.flushMicrotasks();
        expect(harness.shown, ['new.txt']);
        harness.controller.back();
        time.flushMicrotasks();
        expect(harness.shown, ['Docs']);
      });
    });
  });

  group('access', () {
    test('a root that needs a grant asks when it is opened', () {
      harness.source.setAccess(card.id, FileRootAccess.needsGrant);
      harness.run((time) {
        expect(harness.source.accessRequests, isEmpty);
        harness.open(time);
        expect(harness.source.accessRequests, [card.id]);
        expect(harness.source.pageRequests, hasLength(1));
        expect(harness.shown, ['Docs', 'notes.txt']);
      });
    });

    test('a refusal is a phase; access given later lists the level', () {
      harness.source
        ..setAccess(card.id, FileRootAccess.needsGrant)
        ..grant = FileRootAccess.denied;
      harness.run((time) {
        harness.open(time);
        expect(
          harness.folder.phase.value,
          isA<FileLevelPhase$NoAccess>().having(
            (p) => p.access,
            'access',
            FileRootAccess.denied,
          ),
        );
        expect(harness.events, isEmpty);
        harness.source.setAccess(card.id, FileRootAccess.available);
        time.flushMicrotasks();
        expect(harness.shown, ['Docs', 'notes.txt']);
      });
    });

    test('asked again from the level, once at a time', () {
      harness.source
        ..setAccess(card.id, FileRootAccess.needsGrant)
        ..grant = FileRootAccess.needsGrant;
      harness.run((time) {
        harness.open(time);
        expect(harness.folder.phase.value, isA<FileLevelPhase$NoAccess>());
        harness.source.grant = FileRootAccess.available;
        harness.controller
          ..requestAccess()
          ..requestAccess();
        time.flushMicrotasks();
        expect(harness.source.accessRequests, hasLength(2));
        expect(harness.shown, ['Docs', 'notes.txt']);
      });
    });
  });

  group('recent files', () {
    final local = [fileNamed('b.txt', day: 2), fileNamed('a.txt')];
    List<String> shownRecents() => namesOf(
      (harness.controller.recents.value as FileRecentsPhase$Ready).files,
    );

    test('none without a source, and none when every source is empty', () {
      harness.run((time) {
        expect(harness.controller.recents.value, isA<FileRecentsPhase$None>());
      });
      harness
        ..recents = [FakeRecentFiles()]
        ..run((time) {
          expect(
            harness.controller.recents.value,
            isA<FileRecentsPhase$None>(),
          );
        });
    });

    test('load, then show the first source that has files', () {
      late Completer<void> gate;
      final sent = FakeRecentFiles(kind: RecentFilesKind.sent, files: local);
      harness
        ..recents = [FakeRecentFiles(), sent]
        ..run(
          arrange: () {
            gate = Completer();
            sent.hold = gate.future;
          },
          (time) {
            final recents = harness.controller.recents;
            expect(recents.value, isA<FileRecentsPhase$Loading>());
            gate.complete();
            time.flushMicrotasks();
            expect(shownRecents(), ['b.txt', 'a.txt']);
            expect(
              (recents.value as FileRecentsPhase$Ready).kind,
              RecentFilesKind.sent,
            );
          },
        );
    });

    test('a failure is a phase', () {
      harness
        ..recents = [FakeRecentFiles()..failure = 'offline']
        ..run((time) {
          expect(
            harness.controller.recents.value,
            isA<FileRecentsPhase$Failed>(),
          );
        });
    });

    test('follow the sort', () {
      harness
        ..recents = [FakeRecentFiles(files: local)]
        ..run((time) {
          harness.controller.toggleSort();
          time.flushMicrotasks();
          expect(shownRecents(), ['a.txt', 'b.txt']);
        });
    });

    test('page once at a time; a source without the sort is sorted whole', () {
      final source = FakeRecentFiles(
        kind: RecentFilesKind.sent,
        files: [
          fileNamed('c.txt'),
          fileNamed('b.txt', day: 3),
          fileNamed('a.txt', day: 2),
        ],
        appliesSort: false,
      );
      harness
        ..pageSize = 2
        ..recents = [source]
        ..run((time) {
          expect(shownRecents(), ['b.txt', 'c.txt']);
          harness.controller
            ..loadMore()
            ..loadMore();
          time.flushMicrotasks();
          expect(source.requests, hasLength(2));
          expect(shownRecents(), ['b.txt', 'a.txt', 'c.txt']);
          harness.controller.loadMore();
          time.flushMicrotasks();
          expect(source.requests, hasLength(2));
        });
    });

    test('refresh reads everything shown again, with no blank between', () {
      final source = FakeRecentFiles(files: local);
      harness
        ..recents = [source]
        ..run((time) {
          source.files = [fileNamed('new.txt')];
          harness.controller.refresh();
          expect(shownRecents(), ['b.txt', 'a.txt']);
          time.flushMicrotasks();
          expect(shownRecents(), ['new.txt']);
        });
    });
  });

  group('the search button', () {
    test(r'$Android: at the root, and in a folder with files', () {
      harness.source.setLevel(card.id, docs.path, [deep]);
      harness.run((time) {
        final offered = harness.controller.searchOffered;
        expect(offered.value, isTrue);
        harness.open(time);
        expect(offered.value, isTrue);
        harness.enter(time, docs);
        expect(offered.value, isFalse);
      });
    });

    test('never over the gallery', () {
      harness.run((time) {
        harness.open(time, gallery);
        expect(harness.controller.searchOffered.value, isFalse);
      });
    });

    test(r'$IOS: while recents load, and above ten', () {
      late Completer<void> gate;
      final recents = FakeRecentFiles(
        files: [for (var i = 0; i < 10; i++) fileNamed('$i.txt')],
      );
      harness
        ..policy = FileBrowserPolicy.$IOS
        ..recents = [recents]
        ..run(
          arrange: () {
            gate = Completer();
            recents.hold = gate.future;
          },
          (time) {
            final offered = harness.controller.searchOffered;
            expect(offered.value, isTrue);
            gate.complete();
            time.flushMicrotasks();
            expect(offered.value, isFalse);
            recents.files = [...recents.files, fileNamed('10.txt')];
            harness.controller.refresh();
            time.flushMicrotasks();
            expect(offered.value, isTrue);
            harness.selection.toggle(FilePick.file(fileNamed('1.txt')));
            expect(offered.value, isFalse);
          },
        );
    });
  });

  test('an answer that lands after dispose changes nothing', () {
    harness.run((time) {
      final gate = Completer<void>();
      harness.source.hold = gate.future;
      harness.controller
        ..open(card)
        ..dispose();
      gate.complete();
      time.flushMicrotasks();
    });
  });
}

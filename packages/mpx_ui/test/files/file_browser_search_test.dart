import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';

import 'file_browser_harness.dart';

const Duration _local = Duration(milliseconds: 300);
const Duration _rested = Duration(milliseconds: 350);
const Duration _tick = Duration(milliseconds: 1);

final class _Throwing implements FileSearchSource {
  @override
  Future<FileSearchOutcome> search(
    FileSearchQuery query, {
    FileCursor? cursor,
  }) async => throw StateError('secret query');
}

void main() {
  late BrowserHarness harness;
  late FakeFileSearchSource remote;

  setUp(() {
    remote = FakeFileSearchSource(
      sections: [
        FileSearchSection('May', [
          fileNamed('note may 1.txt'),
          fileNamed('note may 2.txt'),
        ]),
        FileSearchSection('April', [
          fileNamed('note april.txt'),
          fileNamed('other.txt'),
        ]),
      ],
    );
    harness = BrowserHarness()
      ..search = remote
      ..recents = [
        FakeRecentFiles(
          files: [fileNamed('My Notes.txt', day: 2), fileNamed('photo.png')],
        ),
      ];
  });

  FileSearchPhase phase() => harness.controller.search.value;
  FileSearchPhase$Results results() => phase() as FileSearchPhase$Results;
  FileRemotePhase$Ready found() => results().remote as FileRemotePhase$Ready;

  void search(String text) => harness.controller
    ..openSearch()
    ..typeQuery(text);

  void searchAndRest(FakeAsync time, String text) {
    search(text);
    time.elapse(_rested);
  }

  test('it opens empty, back closes it, and the source is not asked', () {
    harness.run((time) {
      final controller = harness.controller..openSearch();
      expect(phase(), isA<FileSearchPhase$Typing>());
      expect(controller.canGoBack.value, isTrue);
      controller.typeQuery('   ');
      time.elapse(settled);
      expect(phase(), isA<FileSearchPhase$Typing>());
      expect(remote.requests, isEmpty);

      expect(controller.back(), isTrue);
      expect(phase(), isA<FileSearchPhase$Closed>());
      expect(controller.query.value, isEmpty);
      expect(controller.canGoBack.value, isFalse);
      expect(controller.back(), isFalse);
    });
  });

  test('local matches come after their debounce, the source after its own', () {
    harness.run((time) {
      search('note');
      expect(harness.controller.query.value, 'note');
      time.elapse(_local - _tick);
      expect(phase(), isA<FileSearchPhase$Typing>());
      time.elapse(_tick);
      expect(namesOf(results().local), ['My Notes.txt']);
      expect(results().remote, isA<FileRemotePhase$Loading>());
      expect(remote.requests, isEmpty);
      time.elapse(_rested - _local);
      expect(remote.requests, hasLength(1));
      expect(found().sections.map((s) => s.header), ['May', 'April']);
      expect(found().hasMore, isFalse);
    });
  });

  test('a policy that asks the source first still shows both together', () {
    harness.policy = FileBrowserPolicy.$Android.copyWith(
      remoteSearchDebounce: Duration.zero,
    );
    harness.run((time) {
      search('note');
      time.elapse(_local - _tick);
      expect(remote.requests, hasLength(1));
      expect(phase(), isA<FileSearchPhase$Typing>());
      time.elapse(_tick);
      expect(found().sections, hasLength(2));
    });
  });

  test('typing on starts the wait again; the old results stay meanwhile', () {
    harness.run((time) {
      searchAndRest(time, 'note');
      harness.controller.typeQuery('note m');
      time.elapse(_local - _tick);
      harness.controller.typeQuery('note ma');
      time.elapse(_local - _tick);
      expect(results().query, FileSearchQuery('note'));
      time.elapse(_rested);
      expect(results().query, FileSearchQuery('note ma'));
      expect(remote.requests.map((r) => r.query.text), ['note', 'note ma']);
    });
  });

  test('the same query with a space more asks nothing again', () {
    harness.run((time) {
      searchAndRest(time, 'note');
      harness.controller.typeQuery('note ');
      time.elapse(settled);
      expect(remote.requests, hasLength(1));
      expect(found().sections, hasLength(2));
    });
  });

  test('clearing the text goes back to typing', () {
    harness.run((time) {
      searchAndRest(time, 'note');
      harness.controller.typeQuery('');
      expect(phase(), isA<FileSearchPhase$Typing>());
      time.elapse(settled);
      expect(remote.requests, hasLength(1));
    });
  });

  test('an answer to an older query is dropped, whenever it lands', () {
    harness.run((time) {
      final slow = Completer<void>();
      remote.hold = slow.future;
      searchAndRest(time, 'note');
      remote.hold = null;
      searchAndRest(time, 'april');
      expect(found().sections.single.header, 'April');
      slow.complete();
      time.flushMicrotasks();
      expect(results().query, FileSearchQuery('april'));
      expect(found().sections.single.header, 'April');
    });
  });

  test('an answer that lands after closing opens nothing', () {
    harness.run((time) {
      final slow = Completer<void>();
      remote.hold = slow.future;
      searchAndRest(time, 'note');
      harness.controller.closeSearch();
      slow.complete();
      time.flushMicrotasks();
      expect(phase(), isA<FileSearchPhase$Closed>());
    });
  });

  test('pages join a section they cut; a burst asks for one', () {
    harness.search = remote = FakeFileSearchSource(
      sections: remote.sections,
      pageSize: 1,
    );
    harness.run((time) {
      searchAndRest(time, 'note');
      expect(found().sections, [
        FileSearchSection('May', [fileNamed('note may 1.txt')]),
      ]);
      for (var i = 0; i < 5; i++) {
        harness.controller.loadMoreResults();
      }
      expect(found().loadingMore, isTrue);
      time.flushMicrotasks();
      expect(remote.requests, hasLength(2));
      expect(found().sections, [remote.sections.first]);
      harness.controller.loadMoreResults();
      time.flushMicrotasks();
      expect(found().sections.map((s) => s.header), ['May', 'April']);
      expect(found().hasMore, isFalse);
      harness.controller.loadMoreResults();
      time.flushMicrotasks();
      expect(remote.requests, hasLength(3));
    });
  });

  test('a further page that fails keeps what was found and ends there', () {
    harness.search = remote = FakeFileSearchSource(
      sections: remote.sections,
      pageSize: 1,
    );
    harness.run((time) {
      searchAndRest(time, 'note');
      remote.failure = 'offline';
      harness.controller.loadMoreResults();
      time.flushMicrotasks();
      expect(found().sections, hasLength(1));
      expect(found().hasMore, isFalse);
    });
  });

  test('a file already among the local matches is not shown twice', () {
    remote.sections = [
      FileSearchSection('May', [fileNamed('My Notes.txt', day: 9)]),
      FileSearchSection('April', [
        fileNamed('My Notes.txt'),
        fileNamed('note.txt'),
      ]),
    ];
    harness.run((time) {
      searchAndRest(time, 'note');
      expect(found().sections, [
        FileSearchSection('April', [fileNamed('note.txt')]),
      ]);
    });
  });

  group('no results', () {
    test('only once every part has answered', () {
      harness.run((time) {
        search('zzz');
        time.elapse(_local);
        expect(results().isNothing, isFalse);
        time.elapse(_rested - _local);
        expect(results().remote, isA<FileRemotePhase$Nothing>());
        expect(results().isNothing, isTrue);
      });
    });

    test('not when the source failed: that is a state of its own, once the '
        'own files were looked at', () {
      remote.failure = 'offline';
      harness.run((time) {
        searchAndRest(time, 'zzz');
        expect(results().remote, isA<FileRemotePhase$Failed>());
        expect(results().isNothing, isFalse);
        expect(results().isFailed, isTrue);
      });
    });

    test('a failed source leaves the local matches', () {
      remote.failure = 'offline';
      harness.run((time) {
        searchAndRest(time, 'note');
        expect(namesOf(results().local), ['My Notes.txt']);
        expect(results().remote, isA<FileRemotePhase$Failed>());
        expect(results().isFailed, isFalse);
      });
    });

    test('also when there is no source', () {
      harness
        ..search = null
        ..run((time) {
          search('zzz');
          time.elapse(_local);
          expect(results().remote, isA<FileRemotePhase$Off>());
          expect(results().isNothing, isTrue);
          time.elapse(settled);
        });
    });
  });

  group('in a folder', () {
    test('its files are searched, never its folders, nor the source', () {
      harness.run((time) {
        harness.open(time);
        searchAndRest(time, 'o');
        expect(namesOf(results().local), ['notes.txt']);
        expect(results().remote, isA<FileRemotePhase$Off>());
        expect(remote.requests, isEmpty);
      });
    });

    test('all of them, also the ones not listed yet', () {
      harness
        ..pageSize = 2
        ..source.setLevel(card.id, FolderPath.top, [
          for (var i = 0; i < 9; i++) FileEntry.file(fileNamed('$i.txt')),
        ])
        ..run((time) {
          harness.open(time);
          final slow = Completer<void>();
          harness.source.hold = slow.future;
          searchAndRest(time, '8');
          expect(results().localComplete, isFalse);
          expect(results().isNothing, isFalse);
          slow.complete();
          time.flushMicrotasks();
          expect(results().localComplete, isTrue);
          expect(namesOf(results().local), ['8.txt']);
        });
    });

    test('entering one closes the search', () {
      harness.run((time) {
        harness.open(time);
        harness.controller
          ..openSearch()
          ..enter(docs);
        expect(phase(), isA<FileSearchPhase$Closed>());
        time.elapse(settled);
      });
    });

    test('a volume that vanishes closes the search', () {
      harness.run((time) {
        harness.open(time);
        searchAndRest(time, 'note');
        harness.source.removeRoot(card.id);
        time.flushMicrotasks();
        expect(harness.controller.level, isA<FileBrowserLevel$Root>());
        expect(phase(), isA<FileSearchPhase$Closed>());
      });
    });
  });

  test('it does not open over the gallery, or during a level change', () {
    harness.run((time) {
      harness.controller
        ..open(gallery)
        ..openSearch();
      expect(phase(), isA<FileSearchPhase$Closed>());
      time.elapse(settled);
      harness.controller.openSearch();
      expect(phase(), isA<FileSearchPhase$Closed>());
    });
  });

  test('recent files that land while it is open are matched', () {
    late Completer<void> gate;
    final recents = FakeRecentFiles(files: [fileNamed('note.txt')]);
    harness
      ..search = null
      ..recents = [recents]
      ..run(
        arrange: () {
          gate = Completer();
          recents.hold = gate.future;
        },
        (time) {
          searchAndRest(time, 'note');
          expect(results().localComplete, isFalse);
          gate.complete();
          time.flushMicrotasks();
          expect(namesOf(results().local), ['note.txt']);
          expect(results().localComplete, isTrue);
        },
      );
  });

  group('events', () {
    test('an answer, a stale one and a failure, never the query', () {
      final events = RecordingDiagnostics.install();
      harness.run((time) {
        searchAndRest(time, 'note');
        final slow = Completer<void>();
        remote.hold = slow.future;
        searchAndRest(time, 'may');
        remote
          ..hold = null
          ..failure = 'offline';
        searchAndRest(time, 'apr');
        remote.failure = null;
        slow.complete();
        time.flushMicrotasks();
      });
      expect(events.whereCategory('browser'), [
        isMpxEvent(
          level: MpxEventLevel.debug,
          op: FileBrowserOp.searched,
          fields: {
            'length': 4,
            'more': false,
            'result': 'page',
            'sections': 2,
            'count': 3,
          },
        ),
        isMpxEvent(
          level: MpxEventLevel.warning,
          op: FileBrowserOp.searchFailed,
          fields: {'length': 3, 'more': false, 'code': 'offline'},
        ),
        isMpxEvent(
          op: FileBrowserOp.searched,
          fields: {'length': 3, 'more': false, 'result': 'stale'},
        ),
      ]);
    });

    test('a source that throws has failed', () {
      final events = RecordingDiagnostics.install();
      harness
        ..search = _Throwing()
        ..run((time) {
          searchAndRest(time, 'note');
          expect(results().remote, isA<FileRemotePhase$Failed>());
        });
      final event = events.whereOp(FileBrowserOp.searchFailed).single;
      expect(event.fields['code'], 'threw.StateError');
      expect(event.stackTrace, isNotNull);
      expect('${events.events}', isNot(contains('secret')));
    });
  });
}

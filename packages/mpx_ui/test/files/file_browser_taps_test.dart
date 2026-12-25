import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';

import 'file_browser_harness.dart';

final class _BrokenIntake extends Fake implements FileIntake {
  @override
  Future<List<IntakeFile>> pickFiles({
    IntakeFilter filter = IntakeFilter.allFiles,
    bool multiple = true,
  }) async => throw PlatformException(code: 'busy', message: '/secret/path');
}

const LibraryAsset _photo = LibraryAsset(
  id: LibraryAssetId('1'),
  kind: LibraryAssetKind.photo,
);

void main() {
  late BrowserHarness harness;
  final a = fileNamed('a.txt');
  final b = fileNamed('b.txt');
  final empty = fileNamed('empty.txt', size: 0);

  setUp(() => harness = BrowserHarness());

  List<FilePick> selected() => harness.selection.picks;
  List<bool> selectingEvents() => [
    for (final event in harness.eventsOf<FileBrowserEvent$SelectingChanged>())
      event.selecting,
  ];
  List<(FilePick, FileRefusal)> refusals() => [
    for (final event in harness.eventsOf<FileBrowserEvent$Refused>())
      (event.pick, event.reason),
  ];

  group(r'$Android', () {
    test('taps toggle; the first pick and the last are told', () {
      harness.run((time) {
        final controller = harness.controller;
        expect(controller.tap(a), FileBrowserOutcome.toggle);
        expect(controller.longPress(b), FileBrowserOutcome.toggle);
        expect(selected(), [FilePick.file(a), FilePick.file(b)]);
        expect(controller.isSelected(FilePick.file(a)), isTrue);
        expect(controller.selecting.value, isTrue);
        controller
          ..tap(a)
          ..tap(b);
        expect(controller.selecting.value, isFalse);
        expect(selectingEvents(), [true, false]);
        expect(harness.eventsOf<FileBrowserEvent$Delivered>(), isEmpty);
      });
    });

    test('the selection lives through levels and search', () {
      harness.run((time) {
        final controller = harness.controller..tap(a);
        harness.open(time);
        controller.tap(b);
        harness.enter(time, docs);
        controller
          ..openSearch()
          ..typeQuery('report');
        time.elapse(settled);
        final results = controller.search.value as FileSearchPhase$Results;
        controller.tap(results.local.single);
        expect(controller.search.value.isOpen, isTrue);
        controller
          ..back()
          ..back();
        time.elapse(settled);
        controller.back();
        time.elapse(settled);
        expect(controller.level, isA<FileBrowserLevel$Root>());
        expect(selected().map((p) => p.name), ['a.txt', 'b.txt', 'report.pdf']);
      });
    });

    test('taps during a level change do nothing', () {
      harness.run((time) {
        final controller = harness.controller..open(card);
        for (var i = 0; i < 5; i++) {
          expect(controller.tap(a), FileBrowserOutcome.nothing);
          expect(controller.longPress(a), FileBrowserOutcome.nothing);
        }
        expect(harness.selection.isEmpty, isTrue);
        time.elapse(settled);
        expect(controller.tap(a), FileBrowserOutcome.toggle);
      });
    });
  });

  group(r'$IOS', () {
    setUp(() => harness.policy = FileBrowserPolicy.$IOS);

    test('a tap delivers, once per browser', () {
      harness.run((time) {
        final controller = harness.controller;
        expect(controller.tap(a), FileBrowserOutcome.deliver);
        for (var i = 0; i < 5; i++) {
          expect(controller.tap(a), FileBrowserOutcome.nothing);
          expect(controller.tap(b), FileBrowserOutcome.nothing);
        }
        expect(harness.eventsOf<FileBrowserEvent$Delivered>().single.picks, [
          FilePick.file(a),
        ]);
        expect(harness.selection.isEmpty, isTrue);
      });
    });

    test('a finish the host could not make: resumed, the browser delivers '
        'once more', () {
      harness.run((time) {
        final controller = harness.controller
          ..tap(a)
          ..resumePicking();
        expect(controller.state.delivered, isFalse);
        for (var i = 0; i < 5; i++) {
          expect(
            controller.tap(b),
            i == 0 ? FileBrowserOutcome.deliver : FileBrowserOutcome.nothing,
          );
        }
        expect(
          [
            for (final event in harness.eventsOf<FileBrowserEvent$Delivered>())
              event.picks.single,
          ],
          [FilePick.file(a), FilePick.file(b)],
        );
      });
    });

    test('a host may resume from the event itself, and at any time', () {
      harness.run((time) {
        final controller = harness.controller..resumePicking();
        harness.events.clear();
        expect(controller.tap(a), FileBrowserOutcome.deliver);
        controller
          ..resumePicking()
          ..resumePicking();
        expect(harness.selection.isEmpty, isTrue);
        expect(harness.events, hasLength(1));
        expect(controller.longPress(a), FileBrowserOutcome.offerSelect);
      });
    });

    test('a long press offers to select; then taps toggle until none is '
        'left', () {
      harness.run((time) {
        final controller = harness.controller;
        expect(controller.longPress(a), FileBrowserOutcome.offerSelect);
        expect(harness.events, isEmpty);
        expect(controller.select(a), FileBrowserOutcome.startSelecting);
        expect(controller.state.selectMode, isTrue);
        expect(controller.tap(b), FileBrowserOutcome.toggle);
        controller
          ..tap(a)
          ..tap(b);
        expect(controller.state.selectMode, isFalse);
        expect(selectingEvents(), [true, false]);
        expect(controller.tap(a), FileBrowserOutcome.deliver);
      });
    });

    test('a selection the host clears leaves selecting too', () {
      final selection = OrderedFileSelection();
      harness
        ..selection = selection
        ..run((time) {
          harness.controller.select(a);
          selection.clear();
          expect(harness.controller.selecting.value, isFalse);
          expect(harness.controller.tap(a), FileBrowserOutcome.deliver);
        });
    });

    test('something selected elsewhere makes a tap toggle', () {
      harness.selection.toggle(const FilePick.asset(_photo));
      harness.run((time) {
        expect(harness.controller.selecting.value, isTrue);
        expect(harness.controller.tap(a), FileBrowserOutcome.toggle);
        expect(harness.events, isEmpty);
      });
    });
  });

  group('the files picked elsewhere', () {
    List<String> elsewhere() => [
      for (final file in harness.controller.pickedElsewhere.value) file.name,
    ];

    for (final (name, policy) in [
      ('Android', FileBrowserPolicy.$Android),
      ('iOS', FileBrowserPolicy.$IOS),
    ]) {
      test('are the selected ones the recent files lack, in pick order '
          '($name)', () {
        final recent = fileNamed('recent.txt');
        harness
          ..policy = policy
          ..recents = [
            FakeRecentFiles(files: [recent]),
          ]
          ..run((time) {
            expect(elsewhere(), isEmpty);
            harness.selection.toggle(FilePick.file(recent));
            harness.intake.enqueuePick([b, a]);
            harness.controller.open(systemFiles);
            time.flushMicrotasks();
            expect(elsewhere(), ['b.txt', 'a.txt']);

            // Picked once more they stay, and stay in place.
            harness.intake.enqueuePick([a]);
            harness.controller.open(systemFiles);
            time.flushMicrotasks();
            expect(elsewhere(), ['b.txt', 'a.txt']);

            expect(harness.controller.tap(b), FileBrowserOutcome.toggle);
            expect(elsewhere(), ['a.txt']);
          });
      });
    }

    test('wait for the recent files, so that none is listed twice', () {
      late Completer<void> hold;
      final recents = FakeRecentFiles(files: [a]);
      harness
        ..selection = (OrderedFileSelection()
          ..toggle(FilePick.file(a))
          ..toggle(FilePick.file(b)))
        ..recents = [recents]
        ..run(
          arrange: () {
            hold = Completer<void>();
            recents.hold = hold.future;
          },
          (time) {
            expect(elsewhere(), isEmpty);
            hold.complete();
            time.flushMicrotasks();
            expect(elsewhere(), ['b.txt']);
          },
        );
    });

    test('are told only when they change, and never a library item', () {
      harness.run((time) {
        var told = 0;
        harness.controller.pickedElsewhere.addListener(() => told++);
        harness.selection.toggle(FilePick.file(a));
        expect(told, 1);
        harness.controller.tapAsset(_photo);
        expect(elsewhere(), ['a.txt']);
        expect(told, 1);
      });
    });

    test('are left out where the policy says so', () {
      harness
        ..policy = FileBrowserPolicy.$Android.copyWith(
          listsPickedElsewhere: false,
        )
        ..run((time) {
          harness.selection.toggle(FilePick.file(a));
          expect(elsewhere(), isEmpty);
        });
    });
  });

  group('refusals', () {
    test('are told once an attempt, with the reason, and change nothing', () {
      harness
        ..filter = const FileFilter.images()
        ..run((time) {
          final controller = harness.controller;
          expect(controller.tap(a), FileBrowserOutcome.refuse);
          final blank = fileNamed('blank.png', size: 0);
          expect(controller.tap(blank), FileBrowserOutcome.refuse);
          expect(refusals(), [
            (FilePick.file(a), const FileRefusal.filtered()),
            (FilePick.file(blank), const FileRefusal.empty()),
          ]);
          expect(harness.selection.isEmpty, isTrue);
        });
    });

    test('a full selection still lets go', () {
      harness
        ..selection = OrderedFileSelection(cap: 1)
        ..run((time) {
          final controller = harness.controller..tap(a);
          expect(
            controller.refusalOf(FilePick.file(b)),
            const FileRefusal.cap(),
          );
          expect(controller.refusalOf(FilePick.file(a)), isNull);
          expect(controller.tap(b), FileBrowserOutcome.refuse);
          expect(controller.tap(a), FileBrowserOutcome.toggle);
          expect(harness.selection.isEmpty, isTrue);
        });
    });

    test('a refused file is not delivered, and the browser goes on', () {
      harness
        ..policy = FileBrowserPolicy.$IOS
        ..run((time) {
          expect(harness.controller.tap(empty), FileBrowserOutcome.refuse);
          expect(harness.controller.tap(a), FileBrowserOutcome.deliver);
        });
    });
  });

  test('opened for one file, a tap delivers it', () {
    harness
      ..singleSelect = true
      ..run((time) {
        expect(harness.controller.tap(a), FileBrowserOutcome.deliver);
      });
  });

  test('a gallery cell joins the same selection, as an asset', () {
    harness
      ..policy = FileBrowserPolicy.$IOS
      ..run((time) {
        harness.open(time, gallery);
        final controller = harness.controller;
        expect(controller.tapAsset(_photo), FileBrowserOutcome.toggle);
        expect(selected(), [const FilePick.asset(_photo)]);
        controller.back();
        time.elapse(settled);
        expect(controller.tap(a), FileBrowserOutcome.toggle);
        expect(selected(), hasLength(2));
      });
  });

  group('the system picker', () {
    test('opens once for a burst of taps', () {
      harness.run((time) {
        final controller = harness.controller;
        expect(
          controller.open(systemFiles),
          FileBrowserOutcome.openSystemPicker,
        );
        controller
          ..open(systemFiles)
          ..open(systemFiles)
          ..pickFromSystem(systemFiles);
        expect(controller.picking.value, isTrue);
        time.flushMicrotasks();
        expect(harness.intake.pickRequests, hasLength(1));
        expect(controller.picking.value, isFalse);
        expect(controller.level, isA<FileBrowserLevel$Root>());
        controller.open(systemFiles);
        time.flushMicrotasks();
        expect(harness.intake.pickRequests, hasLength(2));
      });
    });

    test('its files join, each through the gate, on both presets', () {
      for (final policy in [
        FileBrowserPolicy.$Android,
        FileBrowserPolicy.$IOS,
      ]) {
        harness = BrowserHarness()..policy = policy;
        harness.run((time) {
          harness.selection.toggle(FilePick.file(a));
          harness.events.clear();
          harness.intake.enqueuePick([a, empty, b, b]);
          harness.controller.open(systemFiles);
          time.flushMicrotasks();
          expect(selected(), [FilePick.file(a), FilePick.file(b)]);
          expect(refusals(), [
            (FilePick.file(empty), const FileRefusal.empty()),
          ]);
          expect(harness.eventsOf<FileBrowserEvent$Delivered>(), isEmpty);
        });
      }
    });

    test('its files are delivered where the policy says so', () {
      harness
        ..policy = FileBrowserPolicy.$Android.copyWith(
          systemPick: SystemPickResult.deliver,
        )
        ..run((time) {
          harness.intake
            ..enqueuePick([empty])
            ..enqueuePick([a, empty, b]);
          harness.controller.open(systemFiles);
          time.flushMicrotasks();
          expect(harness.eventsOf<FileBrowserEvent$Delivered>(), isEmpty);
          harness.controller.open(systemFiles);
          time.flushMicrotasks();
          expect(harness.eventsOf<FileBrowserEvent$Delivered>().single.picks, [
            FilePick.file(a),
            FilePick.file(b),
          ]);
          expect(refusals(), hasLength(2));
        });
    });

    test('is asked for what the browser takes', () {
      harness
        ..singleSelect = true
        ..filter = const FileFilter.images()
        ..run((time) {
          final photo = fileNamed('a.png');
          harness.intake.enqueuePick([photo]);
          harness.controller.open(systemFiles);
          time.flushMicrotasks();
          expect(harness.intake.pickRequests.single, (
            filter: IntakeFilter.images,
            multiple: false,
          ));
          expect(harness.eventsOf<FileBrowserEvent$Delivered>().single.picks, [
            FilePick.file(photo),
          ]);
        });
    });

    test('reports what it gave, and a failure without its message', () {
      final events = RecordingDiagnostics.install();
      harness.run((time) {
        harness.intake.enqueuePick([a, empty]);
        harness.controller.open(systemFiles);
        time.flushMicrotasks();
      });
      expect(
        events.whereCategory('browser').single,
        isMpxEvent(
          op: FileBrowserOp.systemPicked,
          fields: {'count': 2, 'taken': 1, 'refused': 1},
        ),
      );

      events.clear();
      harness.otherIntake = _BrokenIntake();
      harness.run((time) {
        harness.controller.open(systemFiles);
        time.flushMicrotasks();
        expect(
          harness.eventsOf<FileBrowserEvent$SystemPickFailed>().single.root,
          systemFiles,
        );
        expect(harness.controller.picking.value, isFalse);
      });
      expect(
        events.whereCategory('browser').single,
        isMpxEvent(
          level: MpxEventLevel.warning,
          op: FileBrowserOp.systemPickFailed,
          fields: {'code': 'busy'},
        ),
      );
    });
  });
}

import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/mpx_ui.dart';
import 'package:mpx_ui/testing.dart';

import 'picker_editor_driver.dart';

enum _At { idle, typing, pageBusy, opening, inTool, finishing, busy }

enum _Ask { enter, setPhotoHd, back }

void main() {
  final photo = PickerEditorDriver.photo();
  final key = PickerEditorDriver.keyOf(photo);

  Future<PickerEditorDriver> at(WidgetTester tester, _At at) async {
    final d = PickerEditorDriver();
    switch (at) {
      case _At.idle:
        break;
      case _At.typing:
        d.editor.isTyping = true;
      case _At.pageBusy:
        d.page.canBeHeld = false;
      case _At.opening:
        d.enter();
      case _At.inTool:
        await d.goInto(tester);
      case _At.finishing:
        await d.goInto(tester);
        d.draw();
        d.pixels.hold = true;
        d.surface.accept();
        await d.until(tester, () => d.pixels.requests.isNotEmpty);
      case _At.busy:
        d.pixels.hold = true;
        d.setHd(photoHd: true);
        await d.until(tester, () => d.pixels.requests.isNotEmpty);
    }
    return d;
  }

  group('what is taken when', () {
    const taken = {
      _At.idle: {_Ask.enter, _Ask.setPhotoHd},
      _At.typing: {_Ask.setPhotoHd},
      _At.pageBusy: {_Ask.setPhotoHd},
      _At.opening: {_Ask.back},
      _At.inTool: {_Ask.back},
      _At.finishing: {_Ask.back},
      _At.busy: <_Ask>{},
    };
    for (final state in _At.values) {
      for (final ask in _Ask.values) {
        final isTaken = taken[state]!.contains(ask);
        testWidgets('${state.name}: ${ask.name} ${isTaken ? 'yes' : 'no'}', (
          tester,
        ) async {
          final d = await at(tester, state);
          final before = d.state;
          final answer = switch (ask) {
            _Ask.enter => d.enter(tool: EditTool.frame),
            _Ask.setPhotoHd =>
              d.setHd(photoHd: false) || d.setHd(photoHd: true),
            _Ask.back => d.editor.back(),
          };
          expect(answer, isTaken);
          if (!isTaken) expect(d.state, before);
          d.pixels.answerHeld();
          d.pixels.hold = false;
          d.editor.dispose();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump();
          expect(d.lent, 0, reason: 'every original is given back');
        });
      }
    }

    testWidgets('a burst of taps opens one tool', (tester) async {
      final d = PickerEditorDriver();
      expect(
        [for (var i = 0; i < 5; i++) d.enter()],
        [true, false, false, false, false],
      );
      await d.untilInTool(tester);
      expect(d.opened, hasLength(1));
      expect(d.page.holds, 1);
    });

    testWidgets('ends with no tool, also where the policy rests in the crop', (
      tester,
    ) async {
      final d = PickerEditorDriver();
      expect(
        d.enter(policy: EditPolicy.$Android.copyWith(restsInCrop: true)),
        isTrue,
      );
      await d.untilInTool(tester);
      expect(d.surface.home, isNull);
      d.surface.accept();
      await d.untilIdle(tester);
      expect(d.page.isHeld, isFalse);
    });

    testWidgets('only photos have tools, and only those of the policy', (
      tester,
    ) async {
      final d = PickerEditorDriver();
      const video = LibraryAsset(
        id: LibraryAssetId('v'),
        kind: LibraryAssetKind.video,
        dimensions: MediaDimensions(40, 30),
      );
      expect(d.enter(asset: video), isFalse);
      expect(d.editor.toolsFor(video, EditPolicy.$Android), isEmpty);
      expect(
        d.enter(
          policy: EditPolicy.$Android.copyWith(turnedOff: {EditTool.brush}),
        ),
        isFalse,
      );
      expect(d.page.holds, 0);
    });

    testWidgets('the cutout is there only where something finds the objects', (
      tester,
    ) async {
      const policy = EditPolicy.$Android;
      expect(
        policy.toolsFor(EditScenario.sticker, EditSourceKind.photo),
        contains(EditTool.cutout),
      );
      final d = PickerEditorDriver(scenario: EditScenario.sticker);
      expect(
        d.editor.toolsFor(photo, policy),
        isNot(contains(EditTool.cutout)),
      );
      expect(d.enter(tool: EditTool.cutout), isFalse);
    });
  });

  group('a visit', () {
    testWidgets('accepted, it stores what came of it and frees the page', (
      tester,
    ) async {
      final d = PickerEditorDriver();
      await d.goInto(tester);
      expect(d.page.isHeld, isTrue);
      d.draw();
      expect(d.surface.accept(), isTrue);
      var isSettled = false;
      final settled = d.editor.settled.then((_) => isSettled = true);
      expect(isSettled, isFalse);
      await d.untilIdle(tester);
      await settled;

      final result = d.editor.results.value[key]!;
      expect(result.recipe.paint, isNotNull);
      expect(d.changes, [(key, result)]);
      expect(d.files.files.keys, result.files);
      expect(d.page.isHeld, isFalse);
      final picture = d.editor.pictureOf(key)!;
      expect(picture.key, EditedKeys.keyOf(result.stillFile!));
      expect(
        picture.size,
        Size(
          photo.dimensions!.width.toDouble(),
          photo.dimensions!.height.toDouble(),
        ),
      );
      expect(d.page.prepared.single.$1, key);
      expect(d.page.prepared.single.$2!.key, picture.key);
      await tester.pump();
      expect(d.lent, 0);
    });

    testWidgets('cancelled or left without a change, it leaves nothing', (
      tester,
    ) async {
      final d = PickerEditorDriver();
      await d.goInto(tester, tool: EditTool.frame);
      d.surface.cancel();
      await d.untilIdle(tester);
      await d.goInto(tester, tool: EditTool.frame);
      d.surface.accept();
      await d.untilIdle(tester);
      expect(d.changes, isEmpty);
      expect(d.files.writes, isEmpty);
      expect(d.page.isHeld, isFalse);
    });

    testWidgets('the next one goes on from the last, on the original', (
      tester,
    ) async {
      final d = PickerEditorDriver();
      for (var i = 1; i <= 2; i++) {
        await d.goInto(tester);
        d.draw();
        d.surface.accept();
        await d.untilIdle(tester);
        expect(d.editor.results.value[key]!.recipe.paint!.items, hasLength(i));
      }
      expect(d.opened, [photo, photo]);
      expect(
        d.files.files.keys,
        d.editor.results.value[key]!.files,
        reason: 'the files of the one before are gone',
      );
    });

    testWidgets('an edit taken back is no edit', (tester) async {
      final d = PickerEditorDriver();
      await d.goInto(tester);
      d.draw();
      d.surface.accept();
      await d.untilIdle(tester);
      await d.goInto(tester);
      d.surface.session.paint.clear();
      d.surface.accept();
      await d.untilIdle(tester);
      expect(d.editor.results.value, isEmpty);
      expect(d.editor.pictureOf(key), isNull);
      expect(d.changes.last, (key, null));
      expect(d.page.prepared.last, (key, null));
      expect(d.files.files, isEmpty);
    });

    testWidgets('what moved and stands still in the result is told, once', (
      tester,
    ) async {
      final duck = FakeMovingContent();
      // Files in memory: no place for frames.
      final d = PickerEditorDriver(
        entityPicture: (_, _) async => duck.picture(),
      );
      await d.goInto(tester, tool: EditTool.stickers);
      d.surface.session.entities.add(
        EntityPick.host(
          content: const HostContentKey('duck'),
          size: SourceSize(1, 1),
          animated: true,
        ),
      );
      d.surface.accept();
      await d.untilIdle(tester);
      const notice = EditNotice$MotionLost(MotionLoss.still);
      expect(d.editor.notice.value, notice);
      await tester.pump(EditSurfaceController.noticeTime);
      expect(d.editor.notice.value, isNull);

      await d.goInto(tester);
      d.draw();
      d.surface.accept();
      await d.untilIdle(tester);
      expect(d.editor.notice.value, isNull);
    });

    testWidgets('back while the original opens stops it', (tester) async {
      final d = PickerEditorDriver()..enter();
      d.page.onBack!();
      expect(d.state, const PickerEditState$Idle());
      expect(d.page.isHeld, isFalse);
      expect(d.enter(), isTrue, reason: 'the next one is not held up');
      await d.untilInTool(tester);
      expect(d.lent, 1);
    });

    testWidgets('an original that cannot be opened is told', (tester) async {
      final recorder = RecordingDiagnostics.install();
      final d = PickerEditorDriver()..failure = Exception('gone');
      d.enter();
      await d.untilIdle(tester);
      expect(
        recorder.errors.single,
        isMpxEvent(op: EditOp.notOpened, fields: {'what': 'item'}),
      );
      expect(d.editor.notice.value, isA<EditNotice$NotOpened>());
      expect(d.page.isHeld, isFalse);
      await tester.pump(EditSurfaceController.noticeTime);
      expect(d.editor.notice.value, isNull);
    });

    testWidgets(
      'one that cannot be finished stays, and is the user\'s to end',
      (tester) async {
        final d = PickerEditorDriver();
        await d.goInto(tester);
        d.draw();
        d.files.failure = Exception('full');
        d.surface.accept();
        await d.until(
          tester,
          () => switch (d.state) {
            PickerEditState$Open(:final endsItself) => !endsItself,
            _ => false,
          },
        );
        expect(d.surface.notice.value, isA<EditNotice$NotFinished>());
        expect(d.page.isHeld, isTrue);
        d.files.failure = null;
        expect(d.surface.done(), isTrue);
        await d.untilIdle(tester);
        expect(d.editor.results.value, hasLength(1));
      },
    );

    testWidgets('the page that goes ends it without a result', (tester) async {
      final d = PickerEditorDriver();
      await d.goInto(tester);
      d
        ..draw()
        ..editor.leave(FakePickerEditPage());
      expect(d.state, isA<PickerEditState$Open>(), reason: 'another page');
      d.editor.leave(d.page);
      expect(d.state, const PickerEditState$Idle());
      await tester.pump();
      expect(d.lent, 0);
      expect(d.editor.results.value, isEmpty);
      expect(
        d.editor.notice.value,
        const EditNotice$NotFinished(EditLeftOpen()),
        reason: 'what was drawn is lost',
      );
      await tester.pump(EditSurfaceController.noticeTime);
    });

    testWidgets('the page that goes without a change says nothing', (
      tester,
    ) async {
      final d = PickerEditorDriver();
      await d.goInto(tester);
      d.editor.leave(d.page);
      await tester.pump();
      expect(d.editor.notice.value, isNull);
    });
  });

  group('the page goes after the tool was accepted', () {
    // Wherever the edit is on its way to its file.
    for (final (name, wait) in [
      ('at once', Duration.zero),
      ('on the way out', const Duration(milliseconds: 100)),
      ('while its file is made', const Duration(seconds: 1)),
    ]) {
      testWidgets('$name: the result comes all the same', (tester) async {
        final d = PickerEditorDriver();
        await d.goInto(tester);
        d
          ..draw()
          ..surface.accept()
          ..surface.advance(wait);
        await tester.pump();
        d.editor.leave(d.page);
        await d.untilIdle(tester);
        await tester.pump();
        expect(d.editor.results.value, hasLength(1));
        expect(d.lent, 0);
        // Its page is gone: nothing is asked of it.
        expect(d.page.prepared, isEmpty);
      });
    }
  });

  group('the quality', () {
    testWidgets('makes a file without marking the photo edited', (
      tester,
    ) async {
      final d = PickerEditorDriver();
      expect(d.setHd(photoHd: true), isTrue);
      expect(d.editor.photoHdOf(key), isTrue, reason: 'at once');
      await d.untilIdle(tester);
      expect(d.editor.results.value[key]!.settings.photoHd, isTrue);
      expect(d.editor.pictureOf(key), isNull);
      expect(d.page.holds, 0);

      expect(d.setHd(photoHd: false), isTrue);
      expect(d.editor.results.value, isEmpty);
      expect(d.files.files, isEmpty);
    });

    testWidgets('keeps the edit, and an edit keeps it', (tester) async {
      final d = PickerEditorDriver()..setHd(photoHd: true);
      await d.untilIdle(tester);
      await d.goInto(tester);
      d.draw();
      d.surface.accept();
      await d.untilIdle(tester);
      expect(d.editor.photoHdOf(key), isTrue);
      d.setHd(photoHd: false);
      await d.untilIdle(tester);
      expect(d.editor.photoHdOf(key), isFalse);
      expect(d.editor.results.value[key]!.recipe.paint, isNotNull);
    });
  });

  group('the results', () {
    testWidgets('a draft comes back, and goes with its item', (tester) async {
      final first = PickerEditorDriver();
      await first.goInto(tester);
      first.draw();
      first.surface.accept();
      await first.untilIdle(tester);

      final d = PickerEditorDriver(results: first.editor.results.value);
      d.files.files.addAll(first.files.files);
      expect(d.editor.pictureOf(key), isNotNull);
      d.editor.drop(key);
      expect(d.editor.results.value, isEmpty);
      expect(d.editor.pictureOf(key), isNull);
      expect(d.files.files, isEmpty);
    });

    testWidgets('an item dropped while it is edited has none', (tester) async {
      final d = PickerEditorDriver();
      await d.goInto(tester);
      d
        ..draw()
        ..editor.drop(key);
      expect(d.state, const PickerEditState$Idle());
      await tester.pump(const Duration(milliseconds: 100));
      expect(d.editor.results.value, isEmpty);
      expect(d.page.isHeld, isFalse);
    });
  });

  testWidgets('a new text is as large as the page policy has it', (
    tester,
  ) async {
    final size = photo.dimensions!;
    for (final (policy, entities) in [
      (EditPolicy.$Android, EntitiesPolicy.$Android),
      (EditPolicy.$Desktop, EntitiesPolicy.$Desktop),
    ]) {
      final d = PickerEditorDriver();
      expect(d.enter(policy: policy), isTrue);
      await d.untilInTool(tester);
      d.surface.session.entities.addText();
      final text = d.surface.session.entities.selected! as EditEntity$Text;
      expect(text.size, closeTo(entities.textSizesOn(size).first, 1e-5));
    }
  });

  group('the edited picture', () {
    test('has a key of its own, which reads back', () {
      final file = RecipeAssetId('edit-1.jpg');
      final key = EditedKeys.keyOf(file);
      expect(EditedKeys.read(key), file);
      expect(EditedFetcher.handles(key), isTrue);
      expect(EditedKeys.read(LibraryKeys.libraryKeyOf(photo)), isNull);
      expect(
        EditedKeys.read(const MediaKey$External('edited-media:../x')),
        isNull,
      );
    });

    test('is fetched from the files; a missing one fails for good', () async {
      final d = PickerEditorDriver();
      final file = RecipeAssetId('edit-1.jpg');
      d.files.files[file] = Uint8List.fromList([1, 2]);
      FetchRequest of(MediaKey key) => FetchRequest(
        descriptor: MediaDescriptor(key: key, kind: MediaKind.still),
        part: FetchPart.content,
        priority: AssetPriority.visible,
        cancellation: CancellationToken(),
      );
      final fetcher = EditedFetcher(d.files);
      final got = await fetcher.fetch(of(EditedKeys.keyOf(file)));
      expect((got as FetchedBytes).bytes, [1, 2]);
      for (final key in [
        EditedKeys.keyOf(RecipeAssetId('gone.jpg')),
        LibraryKeys.libraryKeyOf(photo),
      ]) {
        await expectLater(fetcher.fetch(of(key)), throwsA(isA<FetchFailure>()));
      }
    });
  });
}

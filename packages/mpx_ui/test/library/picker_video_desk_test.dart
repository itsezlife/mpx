import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_player/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';

import 'picker_editor_driver.dart';

const Duration _s = Duration(seconds: 1);
final LibraryAsset _video = PickerEditorDriver.video();
final LibraryAsset _other = PickerEditorDriver.video(1);
final MediaKey _key = PickerEditorDriver.keyOf(_video);

/// What the user did that is not saved yet.
enum _Change {
  none,
  trim,
  mute,
  quality,
  crop;

  void make(PickerEditorDriver d) => switch (this) {
    none => null,
    trim => d.tools.moveHandle(VideoHandle.end, _s * 8),
    mute => d.tools.toggleMute(),
    quality => d.tools.selectStep(CompressionPreset.side854),
    crop => d.desk.session!.crop.turn(),
  };
}

/// What takes the video from the page.
enum _Leave {
  nothing,
  page,
  next,
  back;

  void take(PickerEditorDriver d) {
    switch (this) {
      case nothing:
        break;
      case page:
        d.editor
          ..leave(d.page)
          ..closeDesk();
      case next:
        d.editor.show(_other, policy: EditPolicy.$Android);
      case back:
        d.editor
          ..show(_other, policy: EditPolicy.$Android)
          ..show(_video, policy: EditPolicy.$Android);
    }
  }
}

void main() {
  testWidgets('on a desktop the page keeps the behaviour its controls are made '
      'for, unless the host has its own', (tester) async {
    const environment = EditEnvironment(
      platform: EditPlatform.macOS,
      width: EditWidthClass.wide,
      input: EditInputClass.pointer,
    );
    final preset = EditPolicy.forEnvironment(environment);
    for (final (policy, expected) in [
      (preset, VideoEditPolicy.$IOS),
      (
        preset.copyWith(video: () => VideoEditPolicy.$Desktop),
        VideoEditPolicy.$Desktop,
      ),
    ]) {
      final d = PickerEditorDriver(hasVideos: true);
      d.editor.show(_video, policy: policy);
      await d.until(tester, () => d.desk.isOpen);
      expect(d.tools.policy, expected);
      d.editor.closeDesk();
      await tester.pump();
    }
  });

  group('what was changed is saved', () {
    // Whatever the change and however the page goes: the result has it.
    for (final change in _Change.values) {
      for (final leave in _Leave.values) {
        testWidgets('${change.name}, ${leave.name}', (tester) async {
          final d = PickerEditorDriver(hasVideos: true);
          await d.showVideo(tester);
          change.make(d);
          // A turn takes its time, and nothing has a canvas here.
          final settled = d.editor.desk.value!;
          leave.take(d);
          if (leave == _Leave.nothing) {
            await tester.pump(PickerVideoDesk.quiet * 2);
          }
          await d.until(
            tester,
            () => leave == _Leave.nothing
                ? !settled.isUnsaved
                : !settled.isOpen && (d.editor.desk.value?.isOpen ?? true),
          );
          final result = d.resultOf(_video);
          switch (change) {
            case _Change.none:
              expect(result, isNull);
              expect(d.changes, isEmpty);
            case _Change.trim:
              expect(result!.recipe.video!.trim!.end, _s * 8);
            case _Change.mute:
              expect(result!.recipe.video!.muted, isTrue);
            case _Change.quality:
              expect(result!.recipe.isEmpty, isTrue);
              expect(result.settings.videoStep, CompressionPreset.side854);
            case _Change.crop:
              expect(result!.recipe.geometry, isNotNull);
          }
          expect(d.files.files.keys.toSet(), result?.files ?? <Object>{});
          // One video is held at a time, the one on the page.
          expect(d.lent, leave == _Leave.page ? 0 : 1);
          // Sought to its cut start, it reads that frame after a rest.
          await tester.pump(_s);
        });
      }
    }
  });

  for (final accepts in [true, false]) {
    testWidgets('a video that stands plays in a tool, and on after it, '
        '${accepts ? 'accepted' : 'cancelled'}', (tester) async {
      final d = PickerEditorDriver(hasVideos: true);
      await d.showVideo(tester, _video);
      expect(d.tools.isPlaying, isFalse);
      await d.goInto(tester, asset: _video);
      expect(d.tools.isPlaying, isTrue);
      accepts ? d.surface.accept() : d.surface.cancel();
      await d.untilIdle(tester);
      expect(d.tools.isPlaying, isTrue);
      expect(d.desk.hold, isNull);
      d.tools.togglePlay();
      expect(d.tools.isPlaying, isFalse);
      await d.desk.save();
      d.editor.dispose();
      await tester.pump(_s);
    });
  }

  testWidgets('changes one after another make files once, after the last', (
    tester,
  ) async {
    final d = PickerEditorDriver(hasVideos: true);
    await d.showVideo(tester);
    for (var i = 10; i > 5; i--) {
      d.tools.moveHandle(VideoHandle.end, _s * i);
      await tester.pump(PickerVideoDesk.quiet ~/ 2);
    }
    expect(d.changes, isEmpty);
    await d.until(tester, () => d.changes.isNotEmpty);
    await tester.pump(_s);
    expect(d.changes, hasLength(1));
    expect(d.resultOf(_video)!.recipe.video!.trim!.end, _s * 6);
  });

  testWidgets('settled has what was changed a moment ago', (tester) async {
    final d = PickerEditorDriver(hasVideos: true);
    await d.showVideo(tester);
    d.tools.toggleMute();
    var isSettled = false;
    d.editor.settled.then((_) => isSettled = true).ignore();
    await d.until(tester, () => isSettled);
    expect(d.resultOf(_video)!.recipe.video!.muted, isTrue);
  });

  group('what changes while the files are made is made too', () {
    // Whoever waits, for these files or for the next, gets the last edit.
    final ways = <String, Future<void> Function(PickerEditorDriver d)>{
      'for the one who asked before it': (d) => d.desk.save(),
      'for a send that waited before it': (d) => d.editor.settled,
      'for the one who asks after it': (d) async {
        d.desk.save().ignore();
        await null;
        await d.desk.save();
      },
      'when the page goes': (d) {
        final desk = d.desk;
        desk.save().ignore();
        return Future.microtask(d.editor.closeDesk).then((_) => desk.closed);
      },
    };
    ways.forEach((name, way) {
      testWidgets(name, (tester) async {
        final d = PickerEditorDriver(hasVideos: true);
        await d.showVideo(tester);
        final tools = d.tools..toggleMute();
        var isDone = false;
        way(d).then((_) => isDone = true).ignore();
        expect(d.changes, isEmpty, reason: 'under way');
        tools.moveHandle(VideoHandle.end, _s * 8);
        await d.until(tester, () => isDone);
        final VideoPart(:muted, :trim) = d.resultOf(_video)!.recipe.video!;
        expect((muted, trim?.end), (true, _s * 8));
        await tester.pump(_s);
        expect(d.changes, hasLength(2), reason: 'one more run, for all');
      });
    });
  });

  testWidgets('files that cannot be made are told, and the next change makes '
      'them', (tester) async {
    final recorder = RecordingDiagnostics.install();
    final d = PickerEditorDriver(hasVideos: true);
    await d.showVideo(tester);
    d.files.failure = Exception('full');
    d.tools.toggleMute();
    await d.until(tester, () => d.editor.notice.value != null);
    expect(d.editor.notice.value, isA<EditNotice$NotFinished>());
    expect(
      recorder.errors.single,
      isMpxEvent(op: EditOp.notFinished, fields: {'what': 'video'}),
    );
    expect(d.changes, isEmpty);
    d.files.failure = null;
    d.tools.moveHandle(VideoHandle.end, _s * 8);
    await d.until(tester, () => d.changes.isNotEmpty);
    final VideoPart(:muted, :trim) = d.resultOf(_video)!.recipe.video!;
    expect((muted, trim!.end), (true, _s * 8));
    await tester.pump(_s * 3);
  });

  testWidgets('undo in a tool brings back a file an earlier result had', (
    tester,
  ) async {
    final d = PickerEditorDriver(hasVideos: true);
    await d.showVideo(tester);
    d.tools.toggleMute();
    await d.until(tester, () => d.changes.length == 1);
    final first = d.resultOf(_video)!;
    d.tools.toggleMute();
    await d.until(tester, () => d.changes.length == 2);
    expect(d.files.files.keys, containsAll(first.files));
    d.editor.closeDesk();
    await d.until(tester, () => d.lent == 0);
    await tester.pump();
    expect(d.files.files.keys.toSet(), d.resultOf(_video)?.files ?? <Object>{});
  });

  group('a tool over the video on the page', () {
    testWidgets('is in the session of the controls, and the player plays on', (
      tester,
    ) async {
      final d = PickerEditorDriver(hasVideos: true);
      await d.showVideo(tester);
      final session = d.desk.session;
      final viewer = d.players.lease(_key)..play();
      d.tools.moveHandle(VideoHandle.end, _s * 8);
      await d.goInto(tester, asset: _video);
      expect(d.surface.session, same(session));
      expect(d.desk.leads, isTrue);
      d
        ..draw()
        ..surface.accept();
      await d.untilIdle(tester);
      await d.until(tester, () => !d.desk.isUnsaved);

      expect(d.page.isHeld, isFalse);
      expect(d.desk.session, same(session));
      expect(viewer.state.value.playing, isTrue);
      expect(d.backend.created, hasLength(1), reason: 'the one player');
      final EditResult(:recipe, :overlay) = d.resultOf(_video)!;
      expect(recipe.paint!.items, hasLength(1));
      expect(recipe.video!.trim!.end, _s * 8);
      expect(overlay, isNotNull);

      d.editor.closeDesk();
      await d.until(tester, () => d.lent == 0);
      final FakePlayerEngine(:state) = d.backend.live.single;
      expect(state.value.looping, isFalse);
      expect(state.value.playing, isTrue);
      viewer.release();
    });

    testWidgets('cancelled, or left with the page, leaves what was before it', (
      tester,
    ) async {
      for (final leaves in [false, true]) {
        final d = PickerEditorDriver(hasVideos: true);
        await d.showVideo(tester);
        d.tools.toggleMute();
        await d.goInto(tester, asset: _video);
        d.draw();
        if (leaves) {
          d.editor
            ..leave(d.page)
            ..closeDesk();
          await d.until(tester, () => d.lent == 0);
          expect(
            d.editor.notice.value,
            const EditNotice$NotFinished(EditLeftOpen()),
          );
          await tester.pump(EditSurfaceController.noticeTime);
        } else {
          d.surface.cancel();
          await d.until(tester, () => d.state is PickerEditState$Open);
          if (d.surface.popups.value case final popup?) {
            popup.close();
            // Asked first: the way out is the user's.
            d.surface.session.cancelTool();
          }
          d.editor.leave(d.page);
          await d.until(tester, () => !d.desk.isUnsaved);
        }
        final recipe = d.resultOf(_video)!.recipe;
        expect(recipe.paint, isNull);
        expect(recipe.video!.muted, isTrue);
        expect(d.page.isHeld, isFalse);
      }
    });

    testWidgets('says so when its change is lost, and only then', (
      tester,
    ) async {
      for (final (name, act, isLost)
          in <(String, void Function(PickerEditorDriver), bool)>[
            ('a change in the tool', (d) => d.draw(), true),
            ('nothing changed', (d) {}, false),
            (
              'accepted, on its way out',
              (d) => d
                ..draw()
                ..surface.accept(),
              false,
            ),
            (
              'taken back',
              (d) => d
                ..draw()
                ..surface.session.undo(),
              false,
            ),
          ]) {
        // Whichever the host tells of first.
        for (final isDeskFirst in [false, true]) {
          final d = PickerEditorDriver(hasVideos: true);
          await d.showVideo(tester);
          await d.goInto(tester, asset: _video);
          act(d);
          if (isDeskFirst) {
            d.editor
              ..closeDesk()
              ..leave(d.page);
          } else {
            d.editor
              ..leave(d.page)
              ..closeDesk();
          }
          await d.until(tester, () => d.lent == 0);
          expect(
            d.editor.notice.value,
            isLost ? isA<EditNotice$NotFinished>() : isNull,
            reason: '$name, desk first: $isDeskFirst',
          );
          await tester.pump(EditSurfaceController.noticeTime);
        }
      }
    });

    testWidgets('dropped with its item, it is no loss', (tester) async {
      final d = PickerEditorDriver(hasVideos: true);
      await d.showVideo(tester);
      await d.goInto(tester, asset: _video);
      d
        ..draw()
        ..editor.drop(_key);
      await d.until(tester, () => d.editor.desk.value?.isOpen ?? false);
      expect(d.editor.notice.value, isNull);
    });

    testWidgets('closes the quality steps or the choice of a cover first', (
      tester,
    ) async {
      final d = PickerEditorDriver(hasVideos: true);
      await d.showVideo(tester);
      expect(d.tools.openQuality(), isTrue);
      await d.goInto(tester, asset: _video);
      expect(d.tools.value.phase, const VideoEditPhase$Idle());
      expect(d.surface.back(), isTrue);
      await d.untilIdle(tester);
      expect(d.editor.results.value, isEmpty);
    });

    testWidgets('can be entered before the video is open', (tester) async {
      final d = PickerEditorDriver(hasVideos: true);
      await d.goInto(tester, asset: _video);
      expect(d.opened, hasLength(1));
      expect(d.surface.session, same(d.desk.session));
      expect(d.enter(tool: EditTool.trim, asset: _video), isFalse);
      d.editor.leave(d.page);
    });
  });

  testWidgets('a video that cannot be opened is told once, and goes as it is', (
    tester,
  ) async {
    final recorder = RecordingDiagnostics.install();
    final d = PickerEditorDriver(hasVideos: true)..failure = Exception('gone');
    const policy = EditPolicy.$Android;
    expect(d.editor.hasControls(_video, policy), isTrue);
    d.editor.show(_video, policy: policy);
    await d.until(tester, () => d.desk.hasFailed);
    expect(d.editor.notice.value, isA<EditNotice$NotOpened>());
    expect(
      recorder.errors.single,
      isMpxEvent(op: EditOp.notOpened, fields: {'what': 'video'}),
    );
    expect(d.editor.hasControls(_video, policy), isFalse);
    d.enter(asset: _video);
    await d.untilIdle(tester);
    expect(d.page.isHeld, isFalse);
    d.editor.closeDesk();
    await tester.pump(_s * 3);
    expect(d.lent, 0);
  });

  testWidgets('one that would be too large says so as it becomes so, and when '
      'it is to be sent; the edit is kept', (tester) async {
    final d = PickerEditorDriver(
      hasVideos: true,
      scenario: EditScenario.attach.copyWith(
        limits: EditScenario.attach.limits.copyWith(uploadLimit: 3000000),
      ),
    );
    await d.showVideo(tester);
    expect(d.editor.notice.value, isA<EditNotice$VideoRefused>());
    expect(d.editor.maySend([_key]), isFalse);
    d.tools.moveHandle(VideoHandle.end, _s * 2);
    await tester.pump(_s * 3);
    expect(d.editor.maySend([_key]), isTrue);
    expect(d.editor.notice.value, isNull);
    d.tools.moveHandle(VideoHandle.end, _s * 19);
    expect(d.editor.notice.value, isA<EditNotice$VideoRefused>());
    d.editor.closeDesk();
    await d.until(tester, () => d.lent == 0);
    // Also once the page is gone.
    expect(d.editor.maySend([_key]), isFalse);
    expect(d.resultOf(_video)!.recipe.video!.trim!.end, _s * 19);
    d.editor.drop(_key);
    expect(d.editor.maySend([_key]), isTrue);
    await tester.pump(_s * 3);
  });

  testWidgets('dropped while it is on the page, it is there as it was', (
    tester,
  ) async {
    final d = PickerEditorDriver(hasVideos: true);
    await d.showVideo(tester);
    d.tools.toggleMute();
    await d.until(tester, () => d.changes.isNotEmpty);
    d.editor.drop(_key);
    await d.until(tester, () => d.editor.desk.value?.isOpen ?? false);
    expect(d.tools.value.isMuted, isFalse);
    expect(d.changes.last, (_key, null));
    await tester.pump();
    expect(d.files.files, isEmpty);
    expect(d.lent, 1);
  });

  testWidgets('its picture: a video still, with its new length and shape', (
    tester,
  ) async {
    final d = PickerEditorDriver(hasVideos: true);
    await d.showVideo(tester);
    expect(d.editor.sizeOf(_key), isNull);
    d.tools.moveHandle(VideoHandle.end, _s * 8);
    d.desk.session!.crop.turn();
    // At once, before its files.
    expect(d.editor.sizeOf(_key), const Size(1080, 1920));
    expect(d.editor.pictureOf(_key), isNull);
    await d.until(tester, () => d.changes.isNotEmpty);
    final picture = d.editor.pictureOf(_key)!;
    expect(picture.duration, _s * 8);
    expect(picture.size, const Size(1080, 1920));
    d.editor.closeDesk();
    await d.until(tester, () => d.lent == 0);
    expect(d.editor.sizeOf(_key), picture.size);
  });
}

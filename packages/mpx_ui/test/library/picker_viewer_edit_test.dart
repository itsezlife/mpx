import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_ui/mpx_ui.dart';
import 'package:mpx_ui/testing.dart';

import 'library_picker_test.dart';
import 'picker_editor_driver.dart';

Finder _press(String label) => find.byWidgetPredicate(
  (widget) => widget is EditorPress && widget.label == label,
);

const _blue = Color(0xFF3366CC);

/// A picker with an editor, its viewer open on the first photo; what the page
/// shows and what the editor opens have one colour.
final class _Host {
  _Host(
    this.tester, {
    bool hasVideos = false,
    bool isEncodable = true,
    bool hasExcerpts = false,
  }) : edit = PickerEditorDriver(hasVideos: hasVideos, hasExcerpts: hasExcerpts)
         ..isEncodable = isEncodable;

  final WidgetTester tester;
  final PickerHarness picker = PickerHarness();
  final PickerEditorDriver edit;

  static Future<_Host> open(
    WidgetTester tester, {
    int index = 0,
    bool hasVideos = false,
    bool isEncodable = true,
    bool hasExcerpts = false,
    double keyboard = 0,
    bool slotHoldsKeyboard = false,
    Widget Function(BuildContext context, PickerViewerItem item)? slotBuilder,
    TargetPlatform? platform,
  }) async {
    final host = _Host(
      tester,
      hasVideos: hasVideos,
      isEncodable: isEncodable,
      hasExcerpts: hasExcerpts,
    );
    await host.picker.pump(
      tester,
      editor: host.edit.editor,
      players: hasVideos ? host.edit.players : null,
      viewerSlot: slotBuilder == null,
      slotBuilder: slotBuilder,
      slotHoldsKeyboard: slotHoldsKeyboard,
      keyboard: keyboard,
      platform: platform,
    );
    host.show();
    await tester.tap(cell(index));
    await host.frames();
    return host;
  }

  final Set<FakeAssetAttempt> _shown = {};

  /// Every picture asked for so far is there.
  void show() {
    for (final attempt in picker.producer.attempts.toList()) {
      if (_shown.add(attempt) && !attempt.isCancelled) {
        attempt.advance(AssetStage.full, fill: _blue);
      }
    }
  }

  Future<void> frames([int count = 20]) async {
    for (var i = 0; i < count; i++) {
      show();
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Runs until [condition], [onFrame] told of every frame.
  Future<void> until(
    bool Function() condition, {
    Future<void> Function()? onFrame,
  }) async {
    for (var i = 0; !condition(); i++) {
      if (i > 400) fail('It never came: ${edit.state}');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      show();
      await tester.pump(const Duration(milliseconds: 16));
      await onFrame?.call();
    }
  }

  bool get isInTool => switch (edit.state) {
    PickerEditState$Open(:final surface) =>
      surface.value.tool != null && surface.value.isResting,
    _ => false,
  };

  bool get isIdle => edit.state is PickerEditState$Idle;

  Future<void> tapWord(String word) async {
    await tester.ensureVisible(_press(word));
    await tester.pump();
    await tester.tap(_press(word).hitTestable());
  }

  Future<void> goInto(String word) async {
    await tapWord(word);
    await until(() => isInTool);
  }

  Future<void> editOnce() async {
    await goInto('Draw');
    edit
      ..draw()
      ..surface.accept();
    await until(() => isIdle);
    await frames(4);
  }

  MediaViewerState get viewer =>
      tester.state<MediaViewerState>(find.byType(MediaViewer));

  /// From where to where the photo's colour goes along a column near its
  /// side, in the frame on screen; null when it is not there.
  Future<(int, int)?> picture() async {
    final layer = RendererBinding.instance.renderViews.first.debugLayer!;
    return tester.runAsync<(int, int)?>(() async {
      final image = await (layer as OffsetLayer).toImage(
        Offset.zero & const Size(390, 800),
      );
      final bytes = (await image.toByteData())!.buffer.asUint8List();
      image.dispose();
      final rows = [
        for (var y = 0; y < 800; y++)
          if (bytes[(y * 390 + 40) * 4 + 2] > 120 &&
              bytes[(y * 390 + 40) * 4] < 90)
            y,
      ];
      return rows.isEmpty ? null : (rows.first, rows.last);
    });
  }
}

Future<void> _back(WidgetTester tester) =>
    Navigator.of(tester.element(find.byType(MediaViewer))).maybePop();

void main() {
  testWidgets('a video this device cannot encode has no tools and no controls, '
      'which is told once', (tester) async {
    final h = await _Host.open(
      tester,
      index: 3,
      hasVideos: true,
      isEncodable: false,
    );
    // It may be open by now.
    final told = <Object>[?h.edit.editor.notice.value];
    h.edit.editor.notice.addListener(() {
      if (h.edit.editor.notice.value case final notice?) told.add(notice);
    });
    await h.until(() => told.isNotEmpty);
    expect(told, [
      const EditNotice$NotOpened(VideoNotEncodable(SourceCodec.h264)),
    ]);
    await h.frames(2);
    expect(find.text('This device cannot edit this video'), findsOneWidget);
    expect(_press('Draw'), findsNothing);
    expect(_press('Mute'), findsNothing);

    final controller = h.viewer.widget.controller!;
    for (final index in [0, 3]) {
      controller.jumpTo(index);
      await h.frames(10);
      expect(_press('Draw'), index == 0 ? findsOneWidget : findsNothing);
    }
    expect(told, hasLength(1));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a zoomed picture asks for no frames once it is told of its '
      'item', (tester) async {
    final h = await _Host.open(tester, hasVideos: true);
    tester
        .stateList<ViewerPhotoPageState>(find.byType(ViewerPhotoPage))
        .forEach((page) => page.zoomTo(3));
    await h.frames(12);
    expect(
      tester
          .stateList<ViewerPhotoPageState>(find.byType(ViewerPhotoPage))
          .any((page) => page.zoom == 3),
      isTrue,
    );
    h.viewer.widget.controller!.controlsVisible = false;
    await h.frames(20);

    var frames = 0;
    for (var i = 0; i < 60; i++) {
      if (tester.binding.hasScheduledFrame) frames++;
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(frames, 0);
  });

  testWidgets('a zoomed video has its controls all the same', (tester) async {
    final h = await _Host.open(tester, index: 3, hasVideos: true);
    await h.until(() => h.edit.editor.desk.value?.isOpen ?? false);
    h.edit.editor.closeDesk();
    await h.frames(4);
    tester
        .stateList<ViewerPhotoPageState>(find.byType(ViewerPhotoPage))
        .forEach((page) => page.zoomTo(3));
    await h.frames(12);
    h.viewer.widget.controller!.controlsVisible = false;
    await h.until(() => h.edit.editor.desk.value?.isOpen ?? false);
  });

  testWidgets('without an editor there is no row and nothing is held', (
    tester,
  ) async {
    final h = PickerHarness();
    await h.pump(tester, viewerSlot: true);
    await tester.tap(cell(0));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(EditorEntryRow), findsNothing);
    expect(find.byType(PickerEditLayer), findsNothing);
    expect(tester.getRect(find.byKey(const ValueKey('slot'))).bottom, 800);
  });

  testWidgets('the row stands under the slot; a video has none, and the slot '
      'does not move', (tester) async {
    final h = await _Host.open(tester);
    expectThemedText(tester);
    final row = tester.getRect(find.byType(EditorEntryRow));
    final slot = find.byKey(const ValueKey('slot'));
    expect(row.bottom, 800);
    expect(tester.getRect(slot).bottom, row.top);
    // Every fourth item is a video.
    h.viewer.widget.controller!.jumpTo(3);
    await h.frames();
    expect(find.byType(EditorEntryRow), findsNothing);
    expect(tester.getRect(slot).bottom, row.top);
  });

  testWidgets('a slot that holds the keyboard has the row on it, which goes '
      'while its field is typed in', (tester) async {
    final focus = FocusNode();
    final text = TextEditingController();
    addTearDown(focus.dispose);
    addTearDown(text.dispose);
    final h = await _Host.open(
      tester,
      slotHoldsKeyboard: true,
      slotBuilder: (context, item) => SizedBox(
        height: 60,
        child: EditableText(
          controller: text,
          focusNode: focus,
          style: const TextStyle(fontSize: 14),
          cursorColor: _blue,
          backgroundCursorColor: _blue,
        ),
      ),
    );
    expect(tester.getRect(find.byType(EditorEntryRow)).bottom, 740);
    focus.requestFocus();
    await tester.pump();
    await tester.pump();
    expect(find.byType(EditorEntryRow), findsNothing);
    expect(h.edit.editor.isTyping, isTrue);
    expect(focus.hasFocus, isTrue, reason: 'the field was not built anew');
    focus.unfocus();
    await tester.pump();
    await tester.pump();
    expect(find.byType(EditorEntryRow), findsOneWidget);
    expect(h.edit.editor.isTyping, isFalse);
  });

  testWidgets('a tool takes the page: no paging, no dismiss, no zoom, and the '
      'bars are away', (tester) async {
    final h = await _Host.open(tester);
    await h.goInto('Crop');
    expectThemedText(tester);
    expect(
      find.byKey(const ValueKey('mpx-picker-viewer-check')).hitTestable(),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('slot')).hitTestable(), findsNothing);
    for (final by in const [Offset(-300, 0), Offset(0, 300)]) {
      await tester.dragFrom(const Offset(195, 400), by);
      await h.frames(10);
    }
    await tester.tapAt(const Offset(195, 400));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(const Offset(195, 400));
    await h.frames(10);
    expect(h.viewer.index, 0);
    expect(h.viewer.isOpen, isTrue);
    expect(h.viewer.dragOffset, 0);
    expect(
      tester.state<ViewerPhotoPageState>(find.byType(ViewerPhotoPage)).zoom,
      1,
    );
    expect(h.picker.selection.keys, isEmpty);
  });

  testWidgets("the system's back and Escape leave the tool, not the viewer", (
    tester,
  ) async {
    final h = await _Host.open(tester);
    for (final leave in <Future<void> Function()>[
      () => _back(tester),
      () => tester.sendKeyEvent(LogicalKeyboardKey.escape),
    ]) {
      await h.goInto('Crop');
      await leave();
      await h.until(() => h.isIdle);
      await h.frames(4);
      expect(h.viewer.isOpen, isTrue);
    }
    await _back(tester);
    await h.frames();
    expect(find.byType(MediaViewer), findsNothing);
  });

  testWidgets('a burst on the row opens one tool', (tester) async {
    final h = await _Host.open(tester);
    await tester.ensureVisible(_press('Draw'));
    await tester.pump();
    final at = tester.getCenter(_press('Draw'));
    for (var i = 0; i < 6; i++) {
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 10));
    }
    await h.until(() => h.isInTool);
    expect(h.edit.opened, hasLength(1));
  });

  testWidgets('the picture stays in its place on the way in and out, before '
      'and after an edit', (tester) async {
    final h = await _Host.open(tester);
    final rest = await h.picture();
    expect(rest, isNotNull);
    // The bars go and come over a picture that rests; the panel moves it.
    bool isResting() => switch (h.edit.state) {
      PickerEditState$Open(:final surface) => surface.panel.value == 0,
      _ => true,
    };
    var frames = 0;
    Future<void> look() async {
      if (!isResting()) return;
      frames++;
      final (top, bottom) = (await h.picture())!;
      expect(
        (top - rest!.$1).abs() <= 1 && (bottom - rest.$2).abs() <= 1,
        isTrue,
        reason: 'frame $frames: $top to $bottom, not $rest; ${h.edit.state}',
      );
    }

    for (var visit = 0; visit < 2; visit++) {
      await h.tapWord('Draw');
      await h.until(() => h.isInTool, onFrame: look);
      h.edit
        ..draw()
        ..surface.accept();
      await h.until(() => h.isIdle, onFrame: look);
      for (var i = 0; i < 5; i++) {
        await h.frames(1);
        await look();
      }
    }
    await h.tapWord('Crop');
    await h.until(() => h.isInTool, onFrame: look);
    h.edit.surface.cancel();
    await h.until(() => h.isIdle, onFrame: look);
    await h.frames(2);
    await look();
    expect(frames, greaterThan(60));
  });

  testWidgets('an edited photo shows edited and marked everywhere, and its '
      'selection stays its own', (tester) async {
    final h = await _Host.open(tester);
    h.picker.selection.toggle(key(0));
    await h.editOnce();
    final edited = h.edit.editor.pictureOf(key(0))!.key;
    Finder shows(Type within) => find.descendant(
      of: find.byType(within, skipOffstage: false),
      matching: find.byWidgetPredicate(
        (widget) => widget is AssetView && widget.content == edited,
        skipOffstage: false,
      ),
      skipOffstage: false,
    );
    expect(shows(MediaViewer), findsOneWidget);
    expect(shows(LibraryGridCell), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(LibraryGridCell, skipOffstage: false),
        matching: find.byKey(
          const ValueKey('mpx-mark-edited'),
          skipOffstage: false,
        ),
        skipOffstage: false,
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey('mpx-picker-viewer-counter')),
      warnIfMissed: false,
    );
    await h.frames(6);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('mpx-picker-viewer-selected')),
        matching: find.byKey(const ValueKey('mpx-mark-edited')),
      ),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(195, 400));
    await h.frames(8);
    expect(h.picker.selection.keys, isEmpty, reason: 'the photo, deselected');
  });

  testWidgets('the selected preview shows it edited too', (tester) async {
    final h = await _Host.open(tester);
    h.picker.selection.toggle(key(0));
    await h.editOnce();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(390, 800)),
          child: AssetCacheProvider(
            scope: h.picker.scope,
            child: PickerSelectionPreview(
              selection: h.picker.selection,
              labels: gridLabels,
              assetOf: (_) => PickerEditorDriver.photo(),
              editor: h.edit.editor,
            ),
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('mpx-mark-edited')), findsOneWidget);
    h.edit.editor.drop(key(0));
    await tester.pump();
    expect(find.byKey(const ValueKey('mpx-mark-edited')), findsNothing);
  });

  testWidgets('a viewer taken away under a tool ends the edit', (tester) async {
    final h = await _Host.open(tester);
    await h.goInto('Draw');
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(h.isIdle, isTrue);
    expect(h.edit.lent, 0);
  });

  testWidgets("over a camera's shots the tools are the same", (tester) async {
    final edit = PickerEditorDriver();
    final picker = PickerHarness();
    final shot = MediaKey$Local('0190a5c8-7b1e-7000-8000-000000000001');
    final captures = ValueNotifier<List<PickerCapture>>([]);
    addTearDown(captures.dispose);
    await picker.pump(
      tester,
      editor: edit.editor,
      viewerSlot: true,
      captures: captures,
    );
    captures.value = [
      PickerCapture(
        key: shot,
        kind: LibraryAssetKind.photo,
        dimensions: const MediaDimensions(3024, 4032),
      ),
    ];
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(MediaViewer), findsOneWidget);
    await tester.ensureVisible(_press('Draw'));
    await tester.pump();
    await tester.tap(_press('Draw'));
    await edit.untilInTool(tester, hasWidget: true);
    edit
      ..draw()
      ..surface.accept();
    await edit.until(tester, hasWidget: true, () {
      for (final attempt in picker.producer.attempts.toList()) {
        if (EditedFetcher.handles(attempt.request.key) &&
            attempt.paintables.isEmpty) {
          attempt.advance(AssetStage.full);
        }
      }
      return edit.state is PickerEditState$Idle;
    });
    expect(edit.editor.results.value.keys, [shot]);
  });

  testWidgets('the whole editor, for a place without the page', (tester) async {
    final edit = PickerEditorDriver();
    late BuildContext at;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            at = context;
            return const SizedBox();
          },
        ),
      ),
    );
    EditResult? result;
    // ignore: unawaited_futures
    edit.editor.open(at, PickerEditorDriver.photo()).then((r) => result = r);
    expect(edit.enter(), isFalse, reason: 'one at a time');
    await edit.until(
      tester,
      () => find.byType(EditSurface).evaluate().isNotEmpty,
    );
    final surface = tester
        .widget<EditSurface>(find.byType(EditSurface))
        .controller;
    await edit.until(
      tester,
      () => surface.session.value is EditSessionState$Editing,
    );
    surface.enter(EditTool.brush);
    await tester.pumpAndSettle();
    surface.session.paint
      ..addShape(PaintShapeKind.ellipse)
      ..releaseShape();
    surface.accept();
    await tester.pumpAndSettle();
    surface.done();
    await edit.until(tester, () => result != null);
    expect(edit.editor.results.value.values, [result]);
    await tester.pumpAndSettle();
    expect(edit.lent, 0);
  });

  group('a video on the page', () {
    final video = PickerEditorDriver.video();

    Future<_Host> open(
      WidgetTester tester, {
      Widget Function(BuildContext context, PickerViewerItem item)? slotBuilder,
    }) async {
      final h = await _Host.open(
        tester,
        index: 3,
        hasVideos: true,
        slotBuilder: slotBuilder,
      );
      await h.until(() => h.edit.editor.desk.value?.isOpen ?? false);
      await h.frames(6);
      return h;
    }

    testWidgets('has its controls on the bars, in place of the seek bar, and '
        'the tools under the slot', (tester) async {
      final h = await open(tester);
      expectThemedText(tester);
      final controls = tester.getRect(find.byType(EditorVideoControls));
      final slot = tester.getRect(find.byKey(const ValueKey('slot')));
      expect(controls.bottom, slot.top);
      expect(controls.width, 390);
      expect(find.byKey(const ValueKey('mpx-viewer-play')), findsOneWidget);
      expect(find.byKey(const ValueKey('mpx-viewer-video-bar')), findsNothing);
      for (final word in ['Crop', 'Draw', 'Mute', 'Cover', 'Quality']) {
        expect(_press(word), findsOneWidget, reason: word);
      }
      expect(find.text('1280x720, 0:20, ~3.4 MB'), findsNothing);
      expect(find.textContaining('1280x720, 0:20'), findsOneWidget);

      // A photo has none of it.
      h.viewer.widget.controller!.jumpTo(4);
      await h.frames();
      expect(find.byType(EditorVideoControls), findsNothing);
      await h.until(() => h.edit.lent == 0);
      expect(h.edit.editor.results.value, isEmpty);
    });

    testWidgets('as it is, it plays as before: once, and back to its start', (
      tester,
    ) async {
      final h = await open(tester);
      final engine = h.edit.backend.latestFor(PickerEditorDriver.keyOf(video))!;
      expect(
        h.edit.backend.created.where((it) => it.key == engine.key),
        hasLength(1),
        reason: 'the viewer and the controls share it',
      );
      await tester.tap(find.byKey(const ValueKey('mpx-viewer-play')));
      await tester.pump();
      engine.advance(const Duration(seconds: 21));
      await h.frames(2);
      expect(engine.state.value.playing, isFalse);
      expect(engine.position, Duration.zero);
    });

    testWidgets('cut, it plays round what is kept', (tester) async {
      final h = await open(tester);
      final engine = h.edit.backend.latestFor(PickerEditorDriver.keyOf(video))!;
      h.edit.tools.moveHandle(VideoHandle.end, const Duration(seconds: 4));
      await tester.tap(find.byKey(const ValueKey('mpx-viewer-play')));
      await tester.pump();
      engine.advance(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 5));
      expect(engine.state.value.playing, isTrue);
      expect(engine.position, lessThan(const Duration(seconds: 1)));
      engine.pause();
      await h.frames(12);
    });

    testWidgets('plays on in its place through a tool, on one player, and '
        'the page then has the new shape', (tester) async {
      final h = await open(tester);
      final engine = h.edit.backend.latestFor(PickerEditorDriver.keyOf(video))!;
      await tester.tap(find.byKey(const ValueKey('mpx-viewer-play')));
      await tester.pump();
      Future<void> onFrame() async {
        expect(find.byType(PlayerView), findsWidgets);
        expect(engine.state.value.playing, isTrue);
      }

      await h.tapWord('Crop');
      await h.until(() => h.isInTool, onFrame: onFrame);
      expect(h.viewer.widget.controller!.isHeld, isTrue);
      h.edit.surface.session.crop.turn();
      await h.frames(12);
      h.edit.surface.accept();
      await h.until(() => h.isIdle, onFrame: onFrame);
      await h.frames(4);

      expect(h.viewer.widget.controller!.isHeld, isFalse);
      expect(h.edit.backend.created.where((e) => e.key == engine.key), [
        engine,
      ]);
      final shown = tester.getSize(find.byType(PickerDeskPicture));
      expect(shown.width / shown.height, closeTo(9 / 16, 0.01));
      expect(find.textContaining('720x1280, 0:20'), findsOneWidget);
      engine.pause();
      await h.until(() => h.edit.resultOf(video) != null);
    });

    testWidgets('closed at once after a change, the grid has the edited '
        'picture and the new length, and the player is given back', (
      tester,
    ) async {
      final h = await open(tester);
      h.edit.tools.moveHandle(VideoHandle.end, const Duration(seconds: 4));
      await tester.pump();
      await _back(tester);
      await h.until(() => h.edit.resultOf(video) != null);
      await h.frames();
      expect(find.byType(MediaViewer), findsNothing);
      expect(h.edit.lent, 0);
      final marks = tester.widget<LibraryAssetMarks>(
        find.descendant(of: cell(3), matching: find.byType(LibraryAssetMarks)),
      );
      expect(marks.edited, isTrue);
      expect(marks.duration, const Duration(seconds: 4));
      expect(
        find.descendant(of: cell(3), matching: find.text('0:04')),
        findsOneWidget,
      );

      // Opened again it is a video still, with its edit.
      await tester.tap(cell(3));
      await h.until(() => h.edit.editor.desk.value?.isOpen ?? false);
      expect(h.edit.tools.value.range.end, const Duration(seconds: 4));
      final item = h.viewer.widget.source.itemAt(3)!;
      expect(item.kind, GalleryMediaKind.video);
      expect(item.poster!.key, h.edit.editor.pictureOf(item.key)!.key);
      await h.frames();
    });

    testWidgets('back closes the quality steps, then the viewer', (
      tester,
    ) async {
      final h = await open(tester);
      await h.tapWord('Quality');
      await h.frames(10);
      await _back(tester);
      await h.frames(10);
      expect(h.edit.tools.value.phase, const VideoEditPhase$Idle());
      expect(find.byType(MediaViewer), findsOneWidget);
      await _back(tester);
      await h.frames();
      expect(find.byType(MediaViewer), findsNothing);
    });

    testWidgets('too large, it says so over the controls', (tester) async {
      final h = await open(tester);
      h.edit.editor.tell(
        const EditNotice$VideoRefused(
          VideoEditRefusal$TooLarge(estimatedBytes: 20, limit: 10),
        ),
      );
      await tester.pump();
      final notice = tester.getRect(
        find.text('The video is too large to send'),
      );
      expect(
        notice.bottom,
        lessThan(tester.getRect(find.byType(EditorVideoControls)).top),
      );
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('the play button stays while a handle is held, and is away '
        'while a cover is chosen', (tester) async {
      final h = await open(tester);
      double play() => tester
          .widget<Opacity>(find.byKey(const ValueKey('mpx-viewer-play-fade')))
          .opacity;
      expect(play(), 1);
      final tools = h.edit.tools;
      final track = tester.getRect(find.byType(EditorVideoControls));
      final finger = await tester.startGesture(
        track.topLeft + Offset(tools.xOf(tools.value.range.end)! + 4, 65),
      );
      for (var move = 0; move < 6; move++) {
        await finger.moveBy(const Offset(-5, 0));
        await h.frames(1);
        expect(play(), 1);
      }
      await finger.up();
      await h.frames(6);
      expect(play(), 1);
      expect(tools.openCover(), isNotNull);
      await h.frames(6);
      expect(play(), 0);
      tools.closeOpen();
      await h.frames(12);
      expect(play(), 1);
    });

    testWidgets('while the chosen quality is on its way the video stands under '
        'a spinner, and the play button comes back with it', (tester) async {
      final h = await _Host.open(
        tester,
        index: 3,
        hasVideos: true,
        hasExcerpts: true,
      );
      await h.until(() => h.edit.editor.desk.value?.isOpen ?? false);
      await h.frames();
      final engine = h.edit.backend.live.single;
      double play() => tester
          .widget<Opacity>(find.byKey(const ValueKey('mpx-viewer-play-fade')))
          .opacity;
      final spinner = find.descendant(
        of: find.byKey(const ValueKey('mpx-viewer-spinner-layer')),
        matching: find.byType(MediaStatusControl),
      );
      h.edit.tools.togglePlay();
      await h.frames(4);
      expect(engine.state.value.playing, isTrue);

      await h.tapWord('Quality');
      await tester.pump();
      expect(engine.state.value.playing, isFalse);
      await tester.pump();
      expect(spinner, findsOneWidget);
      // Nothing was changed, and what it opens with is made all the same.
      await h.until(() => h.edit.excerpts.made.isNotEmpty);
      expect(h.edit.resultOf(PickerEditorDriver.video()), isNull);
      await h.frames(6);
      expect(play(), 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(engine.state.value.playing, isFalse);

      h.edit.excerpts.last.complete();
      await h.until(() => h.edit.desk.still?.isShown ?? false);
      await h.frames(6);
      expect(spinner, findsNothing);
      expect(play(), 1);
      // Nothing is there to be played yet: it waits, and then plays.
      await tester.tap(find.byKey(const ValueKey('mpx-viewer-play')));
      await h.frames(6);
      expect(engine.state.value.playing, isFalse);
      expect(spinner, findsOneWidget);
      h.edit.excerpts.last.complete();
      await h.until(() => h.edit.desk.excerpt?.isShown ?? false);
      await h.frames(6);
      expect(spinner, findsNothing);
      expect(engine.state.value.playing, isTrue);
      h.edit.tools.togglePlay();
      await h.frames(6);
      expect(spinner, findsNothing);
      expect(play(), 1);
      expect(engine.state.value.playing, isFalse);
      await tester.tap(find.byKey(const ValueKey('mpx-viewer-play')));
      await h.frames(4);
      expect(engine.state.value.playing, isTrue);
      expect(h.edit.excerptPlayers.single.state.value.playing, isTrue);
      await _back(tester);
      await h.frames(6);
      expect(engine.state.value.playing, isFalse);
      expect(h.edit.excerptPlayers, isEmpty);
      await _back(tester);
      await h.frames();
    });

    testWidgets('a hand on the timeline of a video that plays never shows the '
        'play button', (tester) async {
      final h = await open(tester);
      double play() => tester
          .widget<Opacity>(find.byKey(const ValueKey('mpx-viewer-play-fade')))
          .opacity;
      final tools = h.edit.tools..togglePlay();
      await h.frames(6);
      final before = play();
      final track = tester.getRect(find.byType(EditorVideoControls));
      final finger = await tester.startGesture(
        track.topLeft + Offset(tools.xOf(tools.value.range.end)! - 60, 65),
      );
      for (var frame = 0; frame < 12; frame++) {
        await finger.moveBy(const Offset(-3, 0));
        await h.frames(1);
        expect(play(), before, reason: 'held, frame $frame');
      }
      await finger.up();
      for (var frame = 0; frame < 12; frame++) {
        await h.frames(1);
        expect(play(), before, reason: 'let go, frame $frame');
      }
      tools.togglePlay();
      await h.frames(6);
      expect(play(), 1);
    });

    testWidgets('nothing plays or pauses the video while a handle is held: not '
        'the play button, not a key, not a click', (tester) async {
      final h = await open(tester);
      final tools = h.edit.tools;
      final track = tester.getRect(find.byType(EditorVideoControls));
      Future<TestGesture> hold(double beside) async {
        final finger = await tester.startGesture(
          track.topLeft +
              Offset(tools.xOf(tools.value.range.end)! + beside, 65),
        );
        await finger.moveBy(const Offset(-30, 0));
        await h.frames(4);
        expect(tools.value.phase, isA<VideoEditPhase$Dragging>());
        return finger;
      }

      Future<void> tryAll() async {
        final button = find.byKey(const ValueKey('mpx-viewer-play'));
        final before = tools.surface.state.value.playing;
        await tester.tap(button, warnIfMissed: false, pointer: 7);
        // Past the wait for a second tap, where the picture took it.
        await h.frames(8);
        expect(tools.surface.state.value.playing, before);
        for (final key in [LogicalKeyboardKey.space, LogicalKeyboardKey.keyK]) {
          await tester.sendKeyEvent(key);
          await h.frames(1);
          expect(tools.surface.state.value.playing, before, reason: '$key');
        }
      }

      var finger = await hold(4);
      expect(find.byKey(const ValueKey('mpx-viewer-play')), findsOneWidget);
      await tryAll();
      await finger.up();
      await h.frames(6);
      expect(tools.isPlaying, isFalse);

      tools.togglePlay();
      await h.frames(6);
      finger = await hold(-60);
      await tryAll();
      await finger.up();
      await h.frames(6);
      expect(tools.isPlaying, isTrue);
      tools.togglePlay();
      await h.frames(6);
    });

    testWidgets('its controls are away while the user types', (tester) async {
      final focus = FocusNode();
      final text = TextEditingController();
      addTearDown(focus.dispose);
      addTearDown(text.dispose);
      final h = await open(
        tester,
        slotBuilder: (context, item) => SizedBox(
          height: 60,
          child: EditableText(
            controller: text,
            focusNode: focus,
            style: const TextStyle(fontSize: 14),
            cursorColor: _blue,
            backgroundCursorColor: _blue,
          ),
        ),
      );
      focus.requestFocus();
      await h.frames(4);
      expect(find.byType(EditorVideoControls), findsNothing);
      focus.unfocus();
      await h.frames(4);
      expect(find.byType(EditorVideoControls), findsOneWidget);
    });
  });

  testWidgets('without a skin of the host the tools look as the platform has '
      'them', (tester) async {
    for (final (platform, look) in [
      (TargetPlatform.macOS, EditorLook.$Desktop),
      (TargetPlatform.windows, EditorLook.$Desktop),
      (TargetPlatform.android, const EditorLook()),
      (TargetPlatform.iOS, const EditorLook(press: EditorPressTokens.$IOS)),
    ]) {
      final h = await _Host.open(tester, platform: platform);
      final skin = h.edit.editor.skinOf(tester.element(_press('Draw')));
      expect((skin as EditorSkin).look, look, reason: platform.name);
      await h.goInto('Draw');
      expect(tester.takeException(), isNull);
      expect(
        find.byType(EditorWindowDrawBar),
        look.form == EditorForm.window ? findsOneWidget : findsNothing,
      );
      await tester.tap(_press('Cancel').hitTestable());
      await h.until(() => h.isIdle);
      await tester.pumpWidget(const SizedBox());
    }
  });
}

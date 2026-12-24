import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_library/mpx_library.dart';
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
  _Host(this.tester);

  final WidgetTester tester;
  final PickerHarness picker = PickerHarness();
  final PickerEditorDriver edit = PickerEditorDriver();

  static Future<_Host> open(
    WidgetTester tester, {
    int index = 0,
    double keyboard = 0,
    bool slotHoldsKeyboard = false,
    Widget Function(BuildContext context, PickerViewerItem item)? slotBuilder,
  }) async {
    final host = _Host(tester);
    await host.picker.pump(
      tester,
      editor: host.edit.editor,
      viewerSlot: slotBuilder == null,
      slotBuilder: slotBuilder,
      slotHoldsKeyboard: slotHoldsKeyboard,
      keyboard: keyboard,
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
}

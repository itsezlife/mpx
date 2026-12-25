import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import '../render_fixtures.dart';
import 'canvas_harness.dart';

/// A canvas with a text on it, under a field of the host's that had the
/// keyboard before. Five logical pixels for one of the picture, which is 50
/// from the canvas's top; the text's letters are squares of 50.
final class _Stage {
  _Stage(
    this.tester, {
    double degrees = 0,
    String says = 'abcd',
    EntityTextLook look = const EntityTextLook(size: 1 / 8),
    String hint = 'Text',
  }) : tool = EntitiesController(
         source: RenderFixtures.size,
         policy: EntitiesPolicy.$Android,
         look: look,
         textHint: hint,
         part: EntitiesPart([
           EditEntity$Text(
             id: const EntityId('text'),
             placement: EntityPlacement(
               center: SourcePoint(40, 30),
               angle: EditAngle.degrees(degrees),
             ),
             text: says,
             style: EntityTextStyle.filled,
             color: const EditColor(0xFFFFFFFF),
             typeface: const TypefaceKey('default'),
             align: EntityTextAlign.center,
             size: 1 / 8,
             maxWidth: 78,
           ),
         ]),
       ) {
    addTearDown(tool.dispose);
    addTearDown(host.dispose);
    tool.addEventListener((event) {
      if (event is EntitiesEvent$Step) steps++;
    });
  }

  final WidgetTester tester;
  final EntitiesController tool;
  final FocusNode host = FocusNode();
  int steps = 0;

  Future<void> open({bool framesHint = false}) async {
    final preview = await tester.preview();
    final canvas = EditCanvasController(frame: preview.frame, tool: tool);
    addTearDown(canvas.dispose);
    this.canvas = EditCanvas(
      controller: canvas,
      preview: preview,
      overlay: EntityTextField(controller: tool, framesHint: framesHint),
    );
    await show();
    host.requestFocus();
    await tester.pump();
    expect(keyboard, isTrue);
  }

  late final Widget canvas;

  // In a host without a text style of its own.
  Future<void> show({bool showsCanvas = true}) => tester.show(
    size: const Size(400, 440),
    EditorTextCheck.unrooted(
      Material(
        child: Column(
          children: [
            SizedBox(height: 40, child: TextField(focusNode: host)),
            Expanded(child: showsCanvas ? canvas : const SizedBox()),
          ],
        ),
      ),
    ),
  );

  Future<void> edit() async {
    tool.startEdit(const EntityId('text'));
    await tester.pump();
    await tester.pump();
  }

  /// A place on the canvas.
  Offset at(double x, double y) => tester.at(x, y + 40);

  bool get keyboard => tester.testTextInput.isVisible;
  bool get isEditing => tool.value.phase is EntitiesPhase$Editing;
  EditableTextState get field => tester.state(
    find.descendant(
      of: find.byType(EntityTextField),
      matching: find.byType(EditableText),
    ),
  );
  String? get says => switch (tool.value.part?.entities) {
    [final EditEntity$Text text] => text.text,
    _ => null,
  };
}

Finder _hint(String says) =>
    find.byWidgetPredicate((widget) => widget is Text && widget.data == says);

/// Where the painted letters of [text] are, without the space a line ends
/// with.
Rect _lettersOf(WidgetTester tester, Finder text) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: text, matching: find.byType(RichText)),
  );
  final box = _wordsIn(paragraph.text.toPlainText())
      .expand(paragraph.getBoxesForSelection)
      .map((box) => box.toRect())
      .reduce((all, line) => all.expandToInclude(line));
  return Rect.fromPoints(
    paragraph.localToGlobal(box.topLeft),
    paragraph.localToGlobal(box.bottomRight),
  );
}

Iterable<TextSelection> _wordsIn(String text) => RegExp(r'\S+')
    .allMatches(text)
    .map(
      (word) => TextSelection(baseOffset: word.start, extentOffset: word.end),
    );

void main() {
  testWidgets('an edit opens with the keyboard and the caret at the end', (
    tester,
  ) async {
    final stage = _Stage(tester);
    await stage.open();
    expect(find.byType(EditableText), findsOneWidget);
    await stage.edit();
    expect(stage.keyboard, isTrue);
    expect(stage.host.hasFocus, isFalse);
    expect(stage.field.widget.focusNode.hasFocus, isTrue);
    expect(
      stage.field.textEditingValue.selection,
      const TextSelection.collapsed(offset: 4),
    );
    // Over the text: its middle is the picture's.
    final box = stage.field.renderEditable.getBoxesForSelection(
      const TextSelection(baseOffset: 0, extentOffset: 4),
    );
    final field = stage.field.renderEditable;
    expect(
      field.localToGlobal(box.first.toRect().topLeft),
      within(distance: 0.5, from: stage.at(100, 175)),
    );
    expect(
      field.localToGlobal(box.last.toRect().bottomRight),
      within(distance: 0.5, from: stage.at(300, 225)),
    );
  });

  testWidgets('what is typed is the text at once, and one step at the end', (
    tester,
  ) async {
    final stage = _Stage(tester);
    await stage.open();
    await stage.edit();
    tester.testTextInput.enterText('ab');
    await tester.pump();
    expect(stage.says, 'ab');
    tester.testTextInput.enterText('abc\nd');
    await tester.pump();
    expect(stage.steps, 0);
    await tester.tapAt(stage.at(20, 380));
    await tester.pump();
    expect(stage.isEditing, isFalse);
    expect(stage.tool.value.selected, isNull);
    expect(stage.says, 'abc\nd');
    expect(stage.steps, 1);
    // More of the same taps do nothing.
    for (var i = 0; i < 5; i++) {
      await tester.tapAt(stage.at(20, 380));
    }
    await tester.pump();
    expect(stage.steps, 1);
  });

  group('when it ends the keyboard closes and does not come back', () {
    for (final (name, end) in <(String, void Function(_Stage))>[
      ('committed', (stage) => stage.tool.commitEdit()),
      ('cancelled', (stage) => stage.tool.cancelEdit()),
      ('undone', (stage) => stage.tool.restore(null)),
      ('deselected', (stage) => stage.tool.select(null)),
      ('deleted', (stage) => stage.tool.remove()),
    ]) {
      testWidgets(name, (tester) async {
        final stage = _Stage(tester);
        await stage.open();
        await stage.edit();
        end(stage);
        await tester.pumpAndSettle();
        expect(find.byType(EditableText), findsOneWidget);
        expect(stage.keyboard, isFalse);
        expect(stage.host.hasFocus, isFalse);
      });
    }

    testWidgets('the whole canvas is gone', (tester) async {
      final stage = _Stage(tester);
      await stage.open();
      await stage.edit();
      tester.testTextInput.enterText('typed');
      await tester.pump();
      await stage.show(showsCanvas: false);
      await tester.pumpAndSettle();
      expect(stage.keyboard, isFalse);
      expect(stage.host.hasFocus, isFalse);
      expect(stage.says, 'typed');
      expect(stage.steps, 1);
    });
  });

  testWidgets('a field the user went to keeps the keyboard at the end', (
    tester,
  ) async {
    final stage = _Stage(tester);
    await stage.open();
    await stage.edit();
    stage.host.requestFocus();
    await tester.pump();
    // The focus went, the edit did not.
    expect(stage.isEditing, isTrue);
    stage.tool.commitEdit();
    await tester.pumpAndSettle();
    expect(stage.host.hasFocus, isTrue);
    expect(stage.keyboard, isTrue);
  });

  testWidgets('a tap on the text puts the caret there and takes the keyboard '
      'again', (tester) async {
    final stage = _Stage(tester);
    await stage.open();
    await stage.edit();
    stage.field.widget.focusNode.unfocus();
    await tester.pumpAndSettle();
    expect(stage.keyboard, isFalse);
    await tester.tapAt(stage.at(153, 200));
    await tester.pumpAndSettle();
    expect(stage.isEditing, isTrue);
    expect(stage.keyboard, isTrue);
    expect(stage.field.textEditingValue.selection.end, 1);
  });

  testWidgets('a new text left empty is taken away', (tester) async {
    final stage = _Stage(tester);
    await stage.open();
    stage.tool
      ..addText()
      ..addText()
      ..addText();
    await tester.pump();
    await tester.pump();
    expect(find.text('Text'), findsOneWidget);
    EditorTextCheck.expectRooted(tester, within: find.byType(EntityTextField));
    expect(stage.keyboard, isTrue);
    // Beside the text there is, and seen before there is a frame.
    expect(
      tester.getCenter(find.text('Text')),
      within(
        distance: 1,
        from: stage.tool.scene.value!.selection!.center + stage.at(0, 0),
      ),
    );
    expect(stage.field.widget.cursorColor, const Color(0xFFFFFFFF));
    await tester.tapAt(stage.at(20, 380));
    await tester.pumpAndSettle();
    expect(stage.tool.value.part!.entities, hasLength(1));
    expect(stage.says, 'abcd');
    expect(stage.steps, 0);
    expect(stage.keyboard, isFalse);
  });

  for (final (align, left) in [
    (EntityTextAlign.start, 0.0),
    (EntityTextAlign.center, 0.5),
    (EntityTextAlign.end, 1.0),
  ]) {
    testWidgets('the hint has the frame and the colour the text will have, '
        '${align.name}', (tester) async {
      final stage = _Stage(
        tester,
        look: EntityTextLook(
          size: 1 / 8,
          align: align,
          color: const EditColor(0xFFFFFFFF),
        ),
      );
      await stage.open(framesHint: true);
      stage.tool.addText();
      await tester.pump();
      await tester.pump();
      final hint = find.text('Text');
      final letters = tester.widget<Text>(hint).style!;
      expect(letters.color, const Color(0xFF000000).withValues(alpha: 0.38));
      expect(stage.field.widget.cursorColor, const Color(0xFF000000));

      Rect? frame;
      expect(
        find.ancestor(of: hint, matching: find.byType(CustomPaint)).first,
        paints..something((method, arguments) {
          if (method != #drawPath) return false;
          frame = (arguments[0] as Path).getBounds();
          return (arguments[1] as Paint).color == const Color(0xFFFFFFFF);
        }),
      );
      // The test font's letters are as wide as they are high: four of them,
      // and a third of one beyond them on either side.
      final size = letters.fontSize!;
      expect(frame!.width, moreOrLessEquals(size * (4 + 2 / 3), epsilon: 0.1));
      final room = tester.getSize(hint).width - size * 4;
      expect(
        frame!.left,
        moreOrLessEquals(room * left - size / 3, epsilon: 0.1),
      );

      tester.testTextInput.enterText('a');
      await tester.pump();
      expect(hint, findsNothing);
    });
  }

  group('the frame is around the hint as around a text that says so', () {
    for (final hint in ['Your text', 'نص جديد']) {
      for (final style in EntityTextStyle.values) {
        for (final align in EntityTextAlign.values) {
          for (final size in [0.5 / 9, 1 / 9, 2 / 9]) {
            testWidgets('$hint, ${style.name}, ${align.name}, '
                '${size.toStringAsFixed(2)}', (tester) async {
              final stage = _Stage(
                tester,
                hint: hint,
                look: EntityTextLook(style: style, align: align, size: size),
              );
              await stage.open();
              stage.tool.addText();
              await tester.pump();
              await tester.pump();
              final box = stage.tool.scene.value!.selection!;
              final letters = _lettersOf(tester, _hint(hint));
              final frame = box.frame.shift(stage.at(0, 0));
              for (final corner in [letters.topLeft, letters.bottomRight]) {
                expect(
                  frame.contains(corner),
                  isTrue,
                  reason: '$letters in $frame',
                );
              }
              expect(
                letters.center.dx,
                moreOrLessEquals(frame.center.dx, epsilon: 1),
              );

              // Letter by letter: many at once are a paste, which is fitted.
              for (var i = 1; i <= hint.length; i++) {
                tester.testTextInput.enterText(hint.substring(0, i));
              }
              await tester.pump();
              expect(_hint(hint), findsNothing);
              expect(stage.tool.scene.value!.selection, box);
              final typed = stage.field.renderEditable;
              final first = _wordsIn(hint)
                  .expand(typed.getBoxesForSelection)
                  .map((box) => box.toRect())
                  .reduce((all, line) => all.expandToInclude(line));
              expect(
                typed.localToGlobal(first.topLeft),
                within(distance: 0.5, from: letters.topLeft),
              );
            });
          }
        }
      }
    }
  });

  testWidgets('another hint while a text is empty moves its frame', (
    tester,
  ) async {
    final stage = _Stage(tester);
    await stage.open();
    stage.tool.addText();
    await tester.pump();
    final before = stage.tool.scene.value!.selection!.size.width;
    stage.tool.textHint = 'Longer';
    await tester.pump();
    expect(find.text('Longer'), findsOneWidget);
    expect(stage.tool.scene.value!.selection!.size.width, greaterThan(before));
    stage.tool.textHint = null;
    await tester.pump();
    expect(find.text('Longer'), findsNothing);
    expect(stage.tool.scene.value!.selection!.size.width, lessThan(before));
    expect(stage.steps, 0);
  });

  testWidgets('Escape drops what was typed, but not while an input method '
      'composes', (tester) async {
    final stage = _Stage(tester);
    await stage.open();
    await stage.edit();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'abcdka',
        selection: TextSelection.collapsed(offset: 6),
        composing: TextRange(start: 4, end: 6),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(stage.isEditing, isTrue);
    tester.testTextInput.enterText('abcdka');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(stage.isEditing, isFalse);
    expect(stage.says, 'abcd');
    expect(stage.steps, 0);
  });

  testWidgets('the shortcuts select all and paste, and a large paste gets '
      'smaller letters', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => switch (call.method) {
        'Clipboard.getData' => {'text': 'a\nb\nc\nd\ne\nf\ng\nh'},
        'Clipboard.hasStrings' => {'value': true},
        _ => null,
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final stage = _Stage(tester);
    await stage.open();
    await stage.edit();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.pump();
    expect(stage.field.textEditingValue.selection.textInside('abcd'), 'abcd');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();
    expect(stage.says, 'a\nb\nc\nd\ne\nf\ng\nh');
    expect((stage.tool.selected! as EditEntity$Text).size, lessThan(1 / 8));
  });

  testWidgets('a text changed by another shows in the field', (tester) async {
    final stage = _Stage(tester);
    await stage.open();
    await stage.edit();
    stage.tool.editText('abXcd');
    await tester.pump();
    expect(stage.field.textEditingValue.text, 'abXcd');
    expect(stage.field.textEditingValue.selection.end, 3);
  });

  for (final degrees in [0.0, 90.0]) {
    testWidgets('the menu stands upright over the selection, turned by '
        '$degrees', (tester) async {
      final stage = _Stage(tester, degrees: degrees);
      await stage.open();
      await stage.edit();
      await tester.longPressAt(stage.at(200, 200));
      await tester.pumpAndSettle();
      // As large and as far from the text as in any field.
      final cut = tester.getRect(find.text('Cut'));
      expect(cut.height, lessThan(30));
      expect(cut.width, greaterThan(cut.height));
      final top = stage.at(200, degrees == 0 ? 175 : 100);
      expect(cut.bottom, inInclusiveRange(top.dy - 40, top.dy));
      expect((cut.center.dx - top.dx).abs(), lessThan(150));
      await tester.tap(find.text('Cut'));
      await tester.pumpAndSettle();
      expect(stage.field.textEditingValue.text, isEmpty);
      expect(stage.isEditing, isTrue);
    });
  }

  for (final degrees in [0.0, 90.0]) {
    testWidgets('a handle hangs from its end and moves it, turned by '
        '$degrees', (tester) async {
      final stage = _Stage(tester, degrees: degrees);
      await stage.open();
      await stage.edit();
      // On the second letter, which with the others is one word.
      final way = Offset.fromDirection(degrees * 3.14159265 / 180);
      final middle = stage.at(200, 200);
      await tester.longPressAt(middle - way * 25);
      await tester.pumpAndSettle();
      expect(
        stage.field.textEditingValue.selection,
        const TextSelection(baseOffset: 0, extentOffset: 4),
      );
      // Its end hangs under the last letter's right side.
      final down = Offset(-way.dy, way.dx);
      final finger = await tester.startGesture(
        middle + way * 100 + down * 25 + way * 6 + down * 8,
      );
      for (var i = 0; i < 10; i++) {
        await finger.moveBy(way * -10);
        await tester.pump();
      }
      await finger.up();
      await tester.pumpAndSettle();
      expect(
        stage.field.textEditingValue.selection,
        const TextSelection(baseOffset: 0, extentOffset: 2),
      );
      expect(stage.isEditing, isTrue);
    });
  }

  testWidgets('works with a mouse: no handles, a drag selects', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      final stage = _Stage(tester);
      await stage.open();
      await stage.edit();
      final mouse = await tester.startGesture(
        stage.at(152, 200),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveTo(stage.at(252, 200));
      await tester.pump();
      await mouse.up();
      await tester.pumpAndSettle();
      expect(
        stage.field.textEditingValue.selection,
        const TextSelection(baseOffset: 1, extentOffset: 3),
      );
      // A click on a control beside the canvas is not the end of the edit.
      expect(stage.field.widget.focusNode.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
      expect(stage.says, 'ad');
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

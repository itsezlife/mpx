import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import '../render_fixtures.dart';
import 'canvas_harness.dart';

const _duck = HostContentKey('duck');
const _cat = HostContentKey('cat');
const _dot = HostContentKey('dot');

/// A text of white letters without a frame on a canvas of 400 x 400, five
/// logical pixels for one of the picture, whose letters are squares of 50 and
/// whose pictures of 60. `duck` and `cat` move, `dot` does not.
final class _Stage {
  _Stage(this.tester, {String says = 'abcd', this.turned = 0})
    : tool = EntitiesController(
        source: RenderFixtures.size,
        policy: EntitiesPolicy.$Android,
        part: EntitiesPart([
          EditEntity$Text(
            id: const EntityId('text'),
            placement: EntityPlacement(
              center: SourcePoint(40, 30),
              angle: EditAngle.degrees(turned),
            ),
            text: says,
            style: EntityTextStyle.plain,
            color: const EditColor(0xFFFFFFFF),
            typeface: const TypefaceKey('default'),
            align: EntityTextAlign.center,
            size: 1 / 8,
            maxWidth: 78,
          ),
        ]),
      );

  final WidgetTester tester;
  final EntitiesController tool;
  final double turned;
  final Map<String, FakeMovingContent> contents = {
    'duck': FakeMovingContent(),
    'cat': FakeMovingContent(duration: const Duration(milliseconds: 500)),
  };
  final List<String> asked = [];
  late final EditPreview preview;
  String? clipboard;

  Future<void> open({bool disableAnimations = false}) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        switch (call.method) {
          case 'Clipboard.setData':
            clipboard = (call.arguments as Map)['text'] as String?;
          case 'Clipboard.getData':
            return {'text': clipboard};
          case 'Clipboard.hasStrings':
            return {'value': clipboard != null};
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final image = RenderFixtures.quarters();
    addTearDown(image.dispose);
    preview = (await tester.runAsync(
      () => EditPreview.load(
        EditSource.image(image),
        maxSide: 80,
        content: RenderContent(
          entityPicture: (key, _) async {
            asked.add(key.value);
            return contents[key.value]?.picture() ??
                HostPicture.still(RenderFixtures.quarters());
          },
        ),
      ),
    ))!;
    final canvas = EditCanvasController(frame: preview.frame, tool: tool);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      canvas.dispose();
      preview.dispose();
      tool.dispose();
    });
    // As a session does: the text under edit is the field's to show.
    void follow() => preview.recipe = RenderFixtures.recipe(
      entities: tool.value.partUnderEdit,
    );
    tool.addListener(follow);
    follow();
    await tester.show(
      EditCanvas(
        controller: canvas,
        preview: preview,
        overlay: Material(
          type: MaterialType.transparency,
          child: EntityTextField(controller: tool, pictures: preview.pictures),
        ),
      ),
      disableAnimations: disableAnimations,
    );
    tool.startEdit(const EntityId('text'));
    await pump();
  }

  Future<void> pump() async {
    for (var i = 0; i < 3; i++) {
      await tester.pump();
      await tester.idle();
    }
  }

  Future<void> pass(int milliseconds) async {
    for (var at = 0; at < milliseconds; at += 16) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.idle();
    }
    await pump();
  }

  Future<void> insert(HostContentKey key) async {
    tool.insert('(${key.value})', picture: key);
    await pump();
  }

  Future<void> press(LogicalKeyboardKey key, {bool control = false}) async {
    if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(key);
    if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await pump();
  }

  EditableTextState get field => tester.state(find.byType(EditableText));

  void select(int start, int end) => field.userUpdateTextEditingValue(
    field.textEditingValue.copyWith(
      selection: TextSelection(baseOffset: start, extentOffset: end),
    ),
    SelectionChangedCause.keyboard,
  );

  /// The text with its pictures as `<key>`.
  String get says {
    final text = tool.value.part!.entities.single as EditEntity$Text;
    final shown = StringBuffer();
    var end = 0;
    for (final InlinePicture(:start, end: after, :content) in text.pictures) {
      expect(text.text.substring(start, after), '(${content.value})');
      shown
        ..write(text.text.substring(end, start))
        ..write('<${content.value}>');
      end = after;
    }
    return '${shown..write(text.text.substring(end))}';
  }

  /// The number of the frame a picture shows at a place of the canvas.
  Future<int> frame(double x, [double y = 200]) async {
    final [red, green, blue, _] = (await tester.shot()).at(
      x.round(),
      y.round(),
    );
    expect((green, blue), (0, 128), reason: 'no picture at $x, $y');
    return red;
  }
}

void main() {
  testWidgets('a picture is one character: the caret passes it, a key takes it '
      'away', (tester) async {
    final stage = _Stage(tester);
    await stage.open();
    stage.select(2, 2);
    await stage.insert(_duck);
    await stage.insert(_cat);
    expect(stage.says, 'ab<duck><cat>cd');
    expect(stage.field.textEditingValue.text, hasLength(6));
    expect(stage.field.textEditingValue.selection.end, 4);

    await stage.press(LogicalKeyboardKey.arrowLeft);
    await stage.press(LogicalKeyboardKey.backspace);
    expect(stage.says, 'ab<cat>cd');
    await stage.press(LogicalKeyboardKey.delete);
    expect(stage.says, 'abcd');
  });

  testWidgets('it takes the place of a selection, another picture too, and '
      'every step is undone', (tester) async {
    final stage = _Stage(tester);
    await stage.open();
    Future<void> settle() => stage.pass(700);
    await settle();
    stage.select(1, 3);
    await stage.insert(_duck);
    await settle();
    expect(stage.says, 'a<duck>d');
    stage.select(1, 2);
    await stage.insert(_cat);
    await settle();
    expect(stage.says, 'a<cat>d');
    stage.select(0, 3);
    await stage.press(LogicalKeyboardKey.backspace);
    await settle();

    await stage.press(LogicalKeyboardKey.keyZ, control: true);
    expect(stage.says, 'a<cat>d');
    await stage.press(LogicalKeyboardKey.keyZ, control: true);
    expect(stage.says, 'a<duck>d');
    await stage.press(LogicalKeyboardKey.keyZ, control: true);
    expect(stage.says, 'abcd');
  });

  testWidgets('copied it is its letters elsewhere, and itself here', (
    tester,
  ) async {
    final stage = _Stage(tester);
    await stage.open();
    stage.select(2, 2);
    await stage.insert(_duck);
    stage.select(1, 4);
    await stage.press(LogicalKeyboardKey.keyC, control: true);
    expect(stage.clipboard, 'b(duck)c');
    stage.select(5, 5);
    await stage.press(LogicalKeyboardKey.keyV, control: true);
    expect(stage.says, 'ab<duck>cdb<duck>c');

    stage.select(2, 3);
    await stage.press(LogicalKeyboardKey.keyX, control: true);
    expect(stage.clipboard, '(duck)');
    expect(stage.says, 'abcdb<duck>c');

    // What came from elsewhere is what it says.
    stage.clipboard = 'x';
    stage.select(0, 0);
    await stage.press(LogicalKeyboardKey.keyV, control: true);
    expect(stage.says, 'xabcdb<duck>c');
  });

  testWidgets('a keyboard types around it', (tester) async {
    final stage = _Stage(tester);
    await stage.open();
    await stage.insert(_duck);
    final value = stage.field.textEditingValue;
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: '${value.text}e',
        selection: TextSelection.collapsed(offset: value.text.length + 1),
      ),
    );
    await stage.pump();
    expect(stage.says, 'abcd<duck>e');
    expect(stage.tool.editSelection, const TextRange.collapsed(11));
  });

  for (final turned in [0.0, 90.0]) {
    testWidgets('it plays in the field, and goes on in the picture, turned by '
        '$turned', (tester) async {
      final stage = _Stage(tester, says: 'ab', turned: turned);
      await stage.open();
      stage.select(1, 1);
      await stage.insert(_duck);
      expect(await stage.frame(200), 0);
      await stage.pass(300);
      expect(await stage.frame(200), inInclusiveRange(7, 10));

      // The same picture, at the same moment, in the very next frame.
      final before = await stage.frame(200);
      stage.tool.commitEdit();
      await tester.pump();
      await tester.pump();
      expect(find.byType(EditableText), findsNothing);
      expect(await stage.frame(200), inInclusiveRange(before, before + 1));
      expect(stage.asked, ['duck']);
      await stage.pass(300);
      expect(await stage.frame(200), inInclusiveRange(before + 7, before + 10));
      stage.tool.startEdit(const EntityId('text'));
      await stage.pump();
      expect(stage.asked, ['duck']);
      expect(stage.contents['duck']!.open, 1);
    });
  }

  testWidgets('the same twice is asked for once and shows one frame', (
    tester,
  ) async {
    final stage = _Stage(tester, says: 'a');
    await stage.open();
    stage.select(0, 0);
    await stage.insert(_duck);
    stage.select(2, 2);
    await stage.insert(_duck);
    await stage.pass(200);
    expect(stage.asked, ['duck']);
    // 60, 50 and 60 wide, their middle at 200.
    expect(await stage.frame(145), await stage.frame(255));
    expect(await stage.frame(145), greaterThan(3));
  });

  testWidgets('nothing asks for frames for a still, with less motion, or when '
      'the last that moves is deleted', (tester) async {
    final stage = _Stage(tester);
    await stage.open();
    await stage.insert(_dot);
    expect(stage.preview.motion.needsFrames.value, isFalse);
    await stage.insert(_duck);
    expect(stage.preview.motion.needsFrames.value, isTrue);
    await stage.press(LogicalKeyboardKey.backspace);
    expect(stage.preview.motion.needsFrames.value, isFalse);
  });

  testWidgets('with less motion it stands at its first frame', (tester) async {
    final stage = _Stage(tester, says: 'ab');
    await stage.open(disableAnimations: true);
    stage.select(1, 1);
    await stage.insert(_duck);
    await stage.pass(200);
    expect(await stage.frame(200), 0);
    expect(stage.preview.motion.needsFrames.value, isFalse);
  });

  testWidgets('the keyboard goes and comes back under the same caret, and a '
      'tap on the text wants it', (tester) async {
    final stage = _Stage(tester);
    await stage.open();
    stage.select(2, 2);
    expect(tester.testTextInput.isVisible, isTrue);
    stage.tool.hideKeyboard();
    await stage.pump();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(stage.field.widget.focusNode.hasFocus, isTrue);
    await stage.insert(_duck);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(stage.says, 'ab<duck>cd');
    stage.tool.showKeyboard();
    await stage.pump();
    expect(tester.testTextInput.isVisible, isTrue);

    stage.tool.hideKeyboard();
    await stage.pump();
    await tester.tapAt(tester.at(120, 200));
    await stage.pump();
    expect(stage.tool.wantsKeyboard.value, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
    // Let a double tap's time go by.
    await stage.pass(400);
  });

  testWidgets('an edit that begins with the panel has no keyboard', (
    tester,
  ) async {
    final stage = _Stage(tester);
    await stage.open();
    stage.tool.commitEdit();
    await stage.pump();
    stage.tool
      ..startEdit(const EntityId('text'))
      ..hideKeyboard();
    await stage.pump();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(stage.field.widget.focusNode.hasFocus, isTrue);
  });
}

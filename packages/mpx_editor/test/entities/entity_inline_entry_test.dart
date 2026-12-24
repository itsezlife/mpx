import 'package:flutter/painting.dart' show TextRange;
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'entities_driver.dart';

const _duck = HostContentKey('duck');
const _cat = HostContentKey('cat');

/// A text being edited, with its pictures written as `<key>` where they are.
final class _Typed {
  _Typed(String says, {List<InlinePicture> pictures = const []})
    : driver = EntitiesDriver(
        EntitiesPolicy.$Android,
        entities: [
          EntitiesDriver.text(says: says).copyWith(pictures: pictures),
        ],
      ) {
    addTearDown(driver.tool.dispose);
    driver.tool.startEdit(const EntityId('text'));
  }

  final EntitiesDriver driver;

  EntitiesController get tool => driver.tool;

  EditEntity$Text get text => switch (driver.phase) {
    EntitiesPhase$Editing(:final text) => text,
    _ => driver.entity('text') as EditEntity$Text,
  };

  String get says {
    final shown = StringBuffer();
    var end = 0;
    for (final InlinePicture(:start, end: after, :content) in text.pictures) {
      shown
        ..write(text.text.substring(end, start))
        ..write('<${content.value}>');
      end = after;
    }
    shown.write(text.text.substring(end));
    return '$shown';
  }

  int get caret {
    expect(tool.editSelection.isCollapsed, isTrue);
    return tool.editSelection.start;
  }
}

void main() {
  test('a picture goes in at the caret, which goes behind it', () {
    final typed = _Typed('abcd');
    // An edit begins at the end.
    typed.tool.insert('(d)', picture: _duck);
    expect((typed.says, typed.caret), ('abcd<duck>', 7));
    typed.tool
      ..editSelection = const TextRange.collapsed(2)
      ..insert('(c)', picture: _cat)
      ..insert('(d)', picture: _duck);
    expect((typed.says, typed.caret), ('ab<cat><duck>cd<duck>', 8));
    expect(typed.text.text, 'ab(c)(d)cd(d)');
    // Letters of the panel go the same way.
    typed.tool.insert('🙂');
    expect((typed.says, typed.caret), ('ab<cat><duck>🙂cd<duck>', 10));
  });

  test('it takes the place of what is selected, pictures too', () {
    final typed = _Typed(
      'a(c)b(c)',
      pictures: [
        InlinePicture(start: 1, end: 4, content: _cat),
        InlinePicture(start: 5, end: 8, content: _cat),
      ],
    );
    typed.tool
      ..editSelection = const TextRange(start: 0, end: 5)
      ..insert('(d)', picture: _duck);
    expect((typed.says, typed.caret), ('<duck><cat>', 3));
    // One for another of the same text.
    typed.tool
      ..editSelection = const TextRange(start: 0, end: 3)
      ..insert('(d)', picture: _cat);
    expect(typed.says, '<cat><cat>');
  });

  test('back takes a picture, a selection or a whole emoji away at once', () {
    final typed = _Typed('a👩‍👧b');
    typed.tool
      ..insert('(duck)', picture: _duck)
      ..deleteBack();
    expect(typed.says, 'a👩‍👧b');
    typed.tool
      ..deleteBack()
      ..deleteBack();
    expect((typed.says, typed.caret), ('a', 1));
    typed.tool
      ..deleteBack()
      ..deleteBack();
    expect((typed.says, typed.caret), ('', 0));

    final other = _Typed('abcd');
    other.tool
      ..editSelection = const TextRange(start: 1, end: 3)
      ..deleteBack();
    expect((other.says, other.caret), ('ad', 1));
  });

  test('all of an edit is one step, taken back whole', () {
    final typed = _Typed('ab');
    typed.tool
      ..insert('(d)', picture: _duck)
      ..insert('(d)', picture: _duck)
      ..commitEdit();
    expect(typed.driver.steps, hasLength(1));
    expect(typed.says, 'ab<duck><duck>');
    typed.tool
      ..startEdit(const EntityId('text'))
      ..deleteBack()
      ..cancelEdit();
    expect(typed.says, 'ab<duck><duck>');
  });

  test('a new text may hold nothing but a picture', () {
    final driver = EntitiesDriver(EntitiesPolicy.$Android);
    addTearDown(driver.tool.dispose);
    driver.tool
      ..addText()
      ..insert(EntitiesController.pictureText, picture: _duck)
      ..commitEdit();
    expect(driver.state.part!.hostContent, {_duck});
  });

  test('without an edit nothing goes in', () {
    final typed = _Typed('ab');
    typed.tool
      ..commitEdit()
      ..insert('(d)', picture: _duck)
      ..deleteBack();
    expect(typed.says, 'ab');
  });

  test('the keyboard is wanted again at each edit', () {
    final typed = _Typed('ab');
    expect(typed.tool.wantsKeyboard.value, isTrue);
    typed.tool.hideKeyboard();
    expect(typed.tool.wantsKeyboard.value, isFalse);
    typed.tool.showKeyboard();
    expect(typed.tool.wantsKeyboard.value, isTrue);
    typed.tool
      ..hideKeyboard()
      ..commitEdit()
      ..startEdit(const EntityId('text'));
    expect(typed.tool.wantsKeyboard.value, isTrue);
  });
}

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';

const _control = LogicalKeyboardKey.controlLeft;
const _meta = LogicalKeyboardKey.metaRight;
const _shift = LogicalKeyboardKey.shiftLeft;
const _alt = LogicalKeyboardKey.altRight;
const _z = (LogicalKeyboardKey.keyZ, PhysicalKeyboardKey.keyZ);
const _y = (LogicalKeyboardKey.keyY, PhysicalKeyboardKey.keyY);
const _escape = (LogicalKeyboardKey.escape, PhysicalKeyboardKey.escape);
// The same keys on another alphabet, and where they are swapped.
const _zThere = (LogicalKeyboardKey(0x44F), PhysicalKeyboardKey.keyZ);
const _yThere = (LogicalKeyboardKey(0x43D), PhysicalKeyboardKey.keyY);
const _zOnY = (LogicalKeyboardKey.keyZ, PhysicalKeyboardKey.keyY);

void main() {
  EditShortcut? of(
    (LogicalKeyboardKey, PhysicalKeyboardKey) key,
    Set<LogicalKeyboardKey> held, {
    required bool isApple,
    bool isRepeat = false,
  }) => EditShortcut.of(
    isRepeat
        ? KeyRepeatEvent(
            physicalKey: key.$2,
            logicalKey: key.$1,
            timeStamp: Duration.zero,
          )
        : KeyDownEvent(
            physicalKey: key.$2,
            logicalKey: key.$1,
            timeStamp: Duration.zero,
          ),
    held: held,
    isApple: isApple,
  );

  // What it is on an Apple system's keyboard, and on any other.
  for (final (name, key, held, onApple, elsewhere) in [
    (
      'Escape',
      _escape,
      <LogicalKeyboardKey>{},
      EditShortcut.back,
      EditShortcut.back,
    ),
    ('Z', _z, <LogicalKeyboardKey>{}, null, null),
    ('Ctrl+Z', _z, {_control}, null, EditShortcut.undo),
    ('Cmd+Z', _z, {_meta}, EditShortcut.undo, null),
    ('Ctrl+Shift+Z', _z, {_control, _shift}, null, EditShortcut.redo),
    ('Cmd+Shift+Z', _z, {_meta, _shift}, EditShortcut.redo, null),
    ('Ctrl+Y', _y, {_control}, null, EditShortcut.redo),
    ('Cmd+Y', _y, {_meta}, null, null),
    ('Ctrl+Alt+Z', _z, {_control, _alt}, null, null),
    ('Ctrl+Cmd+Z', _z, {_control, _meta}, null, null),
    ('Ctrl+Z, no Latin', _zThere, {_control}, null, EditShortcut.undo),
    ('Ctrl+Y, no Latin', _yThere, {_control}, null, EditShortcut.redo),
    ('Ctrl+Z, swapped', _zOnY, {_control}, null, EditShortcut.undo),
  ]) {
    test(name, () {
      expect(of(key, held, isApple: true), onApple);
      expect(of(key, held, isApple: false), elsewhere);
    });
  }

  test('a key that is held down steps on, and goes back once', () {
    expect(
      of(_z, {_control}, isApple: false, isRepeat: true),
      EditShortcut.undo,
    );
    expect(of(_escape, {}, isApple: false, isRepeat: true), isNull);
  });
}

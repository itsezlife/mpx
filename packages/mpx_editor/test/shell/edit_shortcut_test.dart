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
    Map<EditShortcut, List<EditKeys>> shortcuts = EditShortcut.standard,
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
    shortcuts: shortcuts,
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

  test('the keys of a desktop, which the others do not hear', () {
    (LogicalKeyboardKey, PhysicalKeyboardKey) key(
      LogicalKeyboardKey logical,
      PhysicalKeyboardKey physical,
    ) => (logical, physical);
    final enter = key(LogicalKeyboardKey.enter, PhysicalKeyboardKey.enter);
    final delete = key(LogicalKeyboardKey.delete, PhysicalKeyboardKey.delete);
    final backspace = key(
      LogicalKeyboardKey.backspace,
      PhysicalKeyboardKey.backspace,
    );
    final d = key(LogicalKeyboardKey.keyD, PhysicalKeyboardKey.keyD);
    final v = key(LogicalKeyboardKey.keyV, PhysicalKeyboardKey.keyV);
    final s = key(LogicalKeyboardKey.keyS, PhysicalKeyboardKey.keyS);
    for (final (pressed, held, expected) in [
      (enter, <LogicalKeyboardKey>{}, EditShortcut.done),
      (delete, <LogicalKeyboardKey>{}, EditShortcut.delete),
      (backspace, <LogicalKeyboardKey>{}, EditShortcut.delete),
      (d, {_control}, EditShortcut.duplicate),
      (v, {_control}, EditShortcut.paste),
      (v, {_control, _shift}, null),
      (s, {_control}, EditShortcut.flip),
      (d, <LogicalKeyboardKey>{}, null),
      (_z, {_control}, EditShortcut.undo),
    ]) {
      expect(
        of(
          pressed,
          held,
          isApple: false,
          shortcuts: EditPolicy.$Desktop.shortcuts,
        ),
        expected,
      );
      if (pressed == _z) continue;
      for (final policy in [
        EditPolicy.$Android,
        EditPolicy.$IOS,
        EditPolicy.$Web,
      ]) {
        expect(
          of(pressed, held, isApple: false, shortcuts: policy.shortcuts),
          isNull,
        );
      }
    }
  });

  test('a host gives one other keys, and takes one away', () {
    final policy = EditPolicy.$Desktop.copyWith(
      shortcuts: {
        ...EditShortcut.desktop,
        EditShortcut.done: const [],
        EditShortcut.duplicate: const [EditKeys(LogicalKeyboardKey.keyY)],
      },
    );
    const enter = (LogicalKeyboardKey.enter, PhysicalKeyboardKey.enter);
    EditShortcut? pressed((LogicalKeyboardKey, PhysicalKeyboardKey) key) =>
        of(key, {}, isApple: false, shortcuts: policy.shortcuts);
    expect(pressed(enter), isNull);
    expect(pressed(_y), EditShortcut.duplicate);
    expect(EditShortcut.done.nameIn(policy.shortcuts), isNull);
    expect(EditShortcut.duplicate.nameIn(policy.shortcuts), 'Y');
    expect(policy, isNot(EditPolicy.$Desktop));
  });

  test('a key may leave Shift to something else', () {
    const enter = (LogicalKeyboardKey.enter, PhysicalKeyboardKey.enter);
    EditShortcut? pressed(EditKeys keys, Set<LogicalKeyboardKey> held) => of(
      enter,
      held,
      isApple: false,
      shortcuts: {
        EditShortcut.done: [keys],
      },
    );
    const any = EditKeys(LogicalKeyboardKey.enter);
    const alone = EditKeys(LogicalKeyboardKey.enter, withShift: false);
    final shift = {LogicalKeyboardKey.shiftRight};
    expect(pressed(any, shift), EditShortcut.done);
    expect(pressed(alone, shift), isNull);
    expect(pressed(alone, {}), EditShortcut.done);
    expect(pressed(alone, {LogicalKeyboardKey.controlLeft}), EditShortcut.done);
    expect(alone, isNot(any));
  });

  test('a menu names the keys as the system does', () {
    const keys = EditKeys.command(LogicalKeyboardKey.keyZ, shift: true);
    expect(keys.nameFor(isApple: true), '⇧⌘Z');
    expect(keys.nameFor(isApple: false), 'Ctrl+Shift+Z');
    expect(
      const EditKeys(LogicalKeyboardKey.delete).nameFor(isApple: false),
      'Delete',
    );
  });
}

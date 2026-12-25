import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_editor/src/policy/policy.dart';

/// What a key asks of the edit surface.
///
/// Which keys ask for it is a map: [standard], or [desktop] where the pointer
/// and the keyboard are the way to work. A host changes it with
/// `EditPolicy.copyWith(shortcuts:)`; one that is not in the map, or has no
/// keys there, is not heard.
///
/// | | [standard] | [desktop] |
/// | --- | --- | --- |
/// | [back] | Escape | Escape |
/// | [undo] | Ctrl+Z | Ctrl+Z |
/// | [redo] | Ctrl+Shift+Z, and Ctrl+Y but not on a Mac | the same |
/// | [done] | | Enter |
/// | [delete] | | Delete, Backspace |
/// | [duplicate] | | Ctrl+D |
/// | [flip] | | Ctrl+S |
/// | [paste] | | Ctrl+V |
///
/// Ctrl is Cmd on an Apple system. While a text is typed only [back] is heard:
/// the rest are the text's own.
enum EditShortcut {
  /// One level back.
  back,

  /// The last step back.
  undo(repeats: true),

  /// The step that was taken back, again.
  redo(repeats: true),

  /// Keeps what was done in the open tool; outside of the tools it finishes
  /// the edit.
  done,

  /// Takes away what is selected.
  delete,

  /// Adds a copy of what is selected.
  duplicate,

  /// Mirrors what is selected.
  flip,

  /// Asks the host what there is to paste (`EditSlots.paste`).
  paste;

  const EditShortcut({this.repeats = false});

  /// Whether a key that is held down asks again and again.
  final bool repeats;

  /// Whether the keyboard is an Apple system's, in a browser too.
  static bool get isOnApple => EditEnvironment.hasAppleKeys;

  /// What its first keys in [shortcuts] are called on this system; null when
  /// it has none.
  String? nameIn(Map<EditShortcut, List<EditKeys>> shortcuts) {
    for (final keys in shortcuts[this] ?? const <EditKeys>[]) {
      if (!isOnApple || keys.onApple) return keys.nameFor(isApple: isOnApple);
    }
    return null;
  }

  /// The keys of every platform.
  static const Map<EditShortcut, List<EditKeys>> standard = {
    back: [EditKeys(LogicalKeyboardKey.escape)],
    undo: [EditKeys.command(LogicalKeyboardKey.keyZ)],
    redo: [
      EditKeys.command(LogicalKeyboardKey.keyZ, shift: true),
      EditKeys.command(LogicalKeyboardKey.keyY, onApple: false),
    ],
  };

  /// The keys of macOS, Windows and Linux.
  static const Map<EditShortcut, List<EditKeys>> desktop = {
    ...standard,
    done: [
      EditKeys(LogicalKeyboardKey.enter),
      EditKeys(LogicalKeyboardKey.numpadEnter),
    ],
    delete: [
      EditKeys(LogicalKeyboardKey.delete),
      EditKeys(LogicalKeyboardKey.backspace),
    ],
    duplicate: [EditKeys.command(LogicalKeyboardKey.keyD)],
    flip: [EditKeys.command(LogicalKeyboardKey.keyS)],
    paste: [EditKeys.command(LogicalKeyboardKey.keyV)],
  };

  /// What [event] asks for in [shortcuts], with the keys [held] beside it;
  /// null for nothing.
  ///
  /// [isApple] is whether the keyboard is an Apple system's, in a browser too.
  static EditShortcut? of(
    KeyEvent event, {
    required Set<LogicalKeyboardKey> held,
    required bool isApple,
    Map<EditShortcut, List<EditKeys>> shortcuts = standard,
  }) {
    if (event is KeyUpEvent) return null;
    for (final MapEntry(key: shortcut, value: keys) in shortcuts.entries) {
      if (event is KeyRepeatEvent && !shortcut.repeats) continue;
      if (keys.any((it) => it.accepts(event, held: held, isApple: isApple))) {
        return shortcut;
      }
    }
    return null;
  }
}

/// One way to press a shortcut.
@immutable
final class EditKeys {
  /// [key] by itself, whatever is held beside it.
  ///
  /// Turn [withShift] off for a key that means something else with Shift, as
  /// Enter does in a text.
  const EditKeys(this.key, {this.withShift = true})
    : isCommand = false,
      shift = false,
      onApple = true;

  /// [key] with Ctrl, on an Apple system Cmd, and with Shift or without it.
  ///
  /// Turn [onApple] off for keys an Apple system has no use for.
  const EditKeys.command(this.key, {this.shift = false, this.onApple = true})
    : isCommand = true,
      withShift = shift;

  /// The key. A letter is where it is on a Latin keyboard when the user's own
  /// has others.
  final LogicalKeyboardKey key;

  /// Whether Ctrl or Cmd is held with it.
  final bool isCommand;

  /// Whether Shift is.
  final bool shift;

  /// Whether they count while Shift is held.
  final bool withShift;

  /// Whether they count on an Apple system.
  final bool onApple;

  // Not a constant: these keys have an equality of their own.
  static final Map<PhysicalKeyboardKey, LogicalKeyboardKey> _letters = {
    PhysicalKeyboardKey.keyA: LogicalKeyboardKey.keyA,
    PhysicalKeyboardKey.keyB: LogicalKeyboardKey.keyB,
    PhysicalKeyboardKey.keyC: LogicalKeyboardKey.keyC,
    PhysicalKeyboardKey.keyD: LogicalKeyboardKey.keyD,
    PhysicalKeyboardKey.keyE: LogicalKeyboardKey.keyE,
    PhysicalKeyboardKey.keyF: LogicalKeyboardKey.keyF,
    PhysicalKeyboardKey.keyG: LogicalKeyboardKey.keyG,
    PhysicalKeyboardKey.keyH: LogicalKeyboardKey.keyH,
    PhysicalKeyboardKey.keyI: LogicalKeyboardKey.keyI,
    PhysicalKeyboardKey.keyJ: LogicalKeyboardKey.keyJ,
    PhysicalKeyboardKey.keyK: LogicalKeyboardKey.keyK,
    PhysicalKeyboardKey.keyL: LogicalKeyboardKey.keyL,
    PhysicalKeyboardKey.keyM: LogicalKeyboardKey.keyM,
    PhysicalKeyboardKey.keyN: LogicalKeyboardKey.keyN,
    PhysicalKeyboardKey.keyO: LogicalKeyboardKey.keyO,
    PhysicalKeyboardKey.keyP: LogicalKeyboardKey.keyP,
    PhysicalKeyboardKey.keyQ: LogicalKeyboardKey.keyQ,
    PhysicalKeyboardKey.keyR: LogicalKeyboardKey.keyR,
    PhysicalKeyboardKey.keyS: LogicalKeyboardKey.keyS,
    PhysicalKeyboardKey.keyT: LogicalKeyboardKey.keyT,
    PhysicalKeyboardKey.keyU: LogicalKeyboardKey.keyU,
    PhysicalKeyboardKey.keyV: LogicalKeyboardKey.keyV,
    PhysicalKeyboardKey.keyW: LogicalKeyboardKey.keyW,
    PhysicalKeyboardKey.keyX: LogicalKeyboardKey.keyX,
    PhysicalKeyboardKey.keyY: LogicalKeyboardKey.keyY,
    PhysicalKeyboardKey.keyZ: LogicalKeyboardKey.keyZ,
  };

  /// What the keys are called beside a command in a menu: `⇧⌘Z` or
  /// `Ctrl+Shift+Z`.
  String nameFor({required bool isApple}) => isApple
      ? '${shift ? '⇧' : ''}${isCommand ? '⌘' : ''}${key.keyLabel}'
      : '${isCommand ? 'Ctrl+' : ''}${shift ? 'Shift+' : ''}${key.keyLabel}';

  static bool _isLetter(LogicalKeyboardKey key) =>
      key.keyId >= LogicalKeyboardKey.keyA.keyId &&
      key.keyId <= LogicalKeyboardKey.keyZ.keyId;

  /// Whether [event], with the keys [held] beside it, is these keys.
  bool accepts(
    KeyEvent event, {
    required Set<LogicalKeyboardKey> held,
    required bool isApple,
  }) {
    if (isApple && !onApple) return false;
    final pressed = _isLetter(event.logicalKey)
        ? event.logicalKey
        : _letters[event.physicalKey] ?? event.logicalKey;
    if (pressed != key) return false;
    bool has(LogicalKeyboardKey left, LogicalKeyboardKey right) =>
        held.contains(left) || held.contains(right);
    final hasShift = has(
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.shiftRight,
    );
    if (!isCommand) return withShift || !hasShift;
    final hasControl = has(
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.controlRight,
    );
    final hasMeta = has(
      LogicalKeyboardKey.metaLeft,
      LogicalKeyboardKey.metaRight,
    );
    return (isApple ? hasMeta && !hasControl : hasControl && !hasMeta) &&
        // Alt with Control types a letter on many keyboards.
        !has(LogicalKeyboardKey.altLeft, LogicalKeyboardKey.altRight) &&
        shift == hasShift;
  }

  @override
  bool operator ==(Object other) =>
      other is EditKeys &&
      other.key == key &&
      other.isCommand == isCommand &&
      other.shift == shift &&
      other.withShift == withShift &&
      other.onApple == onApple;

  @override
  int get hashCode => Object.hash(key, isCommand, shift, withShift, onApple);
}

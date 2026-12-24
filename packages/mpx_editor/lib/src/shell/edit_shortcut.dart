import 'package:flutter/services.dart';

/// What a key asks of the edit surface.
///
/// | keys | |
/// | --- | --- |
/// | Escape | [back] |
/// | Ctrl+Z, on a Mac Cmd+Z | [undo] |
/// | Ctrl+Shift+Z, on a Mac Cmd+Shift+Z | [redo] |
/// | Ctrl+Y, not on a Mac | [redo] |
///
/// The letters are where they are on a Latin keyboard when the user's own has
/// others.
enum EditShortcut {
  /// One level back.
  back,

  /// The last step back.
  undo,

  /// The step that was taken back, again.
  redo;

  /// What [event] asks for with the keys [held] beside it; null for nothing.
  /// A key that is held down asks for more steps, and once to go back.
  ///
  /// [isApple] is whether the keyboard is an Apple system's, in a browser too.
  static EditShortcut? of(
    KeyEvent event, {
    required Set<LogicalKeyboardKey> held,
    required bool isApple,
  }) {
    if (event is KeyUpEvent) return null;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      return event is KeyDownEvent ? back : null;
    }
    bool has(LogicalKeyboardKey left, LogicalKeyboardKey right) =>
        held.contains(left) || held.contains(right);
    final hasControl = has(
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.controlRight,
    );
    final hasMeta = has(
      LogicalKeyboardKey.metaLeft,
      LogicalKeyboardKey.metaRight,
    );
    final hasShift = has(
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.shiftRight,
    );
    final isAlone = isApple ? hasMeta && !hasControl : hasControl && !hasMeta;
    // Alt with Control types a letter on many keyboards.
    if (!isAlone ||
        has(LogicalKeyboardKey.altLeft, LogicalKeyboardKey.altRight)) {
      return null;
    }
    return switch (_letterOf(event)) {
      LogicalKeyboardKey.keyZ => hasShift ? redo : undo,
      LogicalKeyboardKey.keyY when !isApple && !hasShift => redo,
      _ => null,
    };
  }

  static LogicalKeyboardKey? _letterOf(KeyEvent event) {
    final key = event.logicalKey;
    final isLatin =
        key.keyId >= LogicalKeyboardKey.keyA.keyId &&
        key.keyId <= LogicalKeyboardKey.keyZ.keyId;
    if (isLatin) return key;
    return switch (event.physicalKey) {
      PhysicalKeyboardKey.keyZ => LogicalKeyboardKey.keyZ,
      PhysicalKeyboardKey.keyY => LogicalKeyboardKey.keyY,
      _ => null,
    };
  }
}

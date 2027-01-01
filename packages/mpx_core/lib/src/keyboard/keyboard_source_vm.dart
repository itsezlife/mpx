import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/keyboard/channel_keyboard_source.dart';
import 'package:mpx_core/src/keyboard/keyboard_source.dart';
import 'package:mpx_core/src/keyboard/windows_keyboard_source.dart';
import 'package:mpx_core/src/keyboard/windows_keyboards.dart';

/// The one of the system the app runs on. Linux has none: what a keyboard
/// types is known by its layout there, which names no language, and each
/// desktop keeps the list in a place of its own.
KeyboardSource? $keyboardSource() => switch (defaultTargetPlatform) {
  TargetPlatform.android ||
  TargetPlatform.iOS ||
  TargetPlatform.macOS => ChannelKeyboardSource(),
  TargetPlatform.windows => WindowsKeyboardSource(WindowsKeyboards().report),
  TargetPlatform.linux || TargetPlatform.fuchsia => null,
};

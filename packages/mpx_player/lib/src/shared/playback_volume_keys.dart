import 'package:flutter/services.dart';

/// Hears one press of a volume key, up or down; whether it used it up. A press
/// nobody used changes the volume, as ever.
typedef PlaybackVolumeKeyListener = bool Function();

/// The volume keys of the device, for `SharedPlayer.volumeKeyPressed`.
///
/// ## Contract
///
/// - A press is told once; holding the key tells no more, and nor does its
///   release.
/// - It is told to the listener added last, then to the ones before, until one
///   uses it. The screen in front adds its own on top.
/// - Nothing is read while nobody listens.
///
/// `PlaybackVolumeKeysContract` (in `testing.dart`) holds every implementation
/// to this.
abstract interface class PlaybackVolumeKeys {
  /// Tells [listener] of each press.
  void addListener(PlaybackVolumeKeyListener listener);

  /// Tells [listener] no more.
  void removeListener(PlaybackVolumeKeyListener listener);
}

/// The [PlaybackVolumeKeys] the engine sends to the app as keys of a keyboard:
/// those of Android, where a press that was used does not reach the system.
///
/// iOS sends an app no volume keys, so nothing is told there. A host of iOS
/// that has a way to know of a press implements [PlaybackVolumeKeys] with it.
final class KeyboardVolumeKeys implements PlaybackVolumeKeys {
  /// Creates the keys of [keyboard], the app's when left out.
  KeyboardVolumeKeys({HardwareKeyboard? keyboard}) : _keyboard = keyboard;

  final HardwareKeyboard? _keyboard;
  final List<PlaybackVolumeKeyListener> _listeners = [];

  @override
  void addListener(PlaybackVolumeKeyListener listener) {
    if (_listeners.isEmpty) _keys.addHandler(_pressed);
    _listeners.add(listener);
  }

  @override
  void removeListener(PlaybackVolumeKeyListener listener) {
    if (_listeners.remove(listener) && _listeners.isEmpty) {
      _keys.removeHandler(_pressed);
    }
  }

  HardwareKeyboard get _keys => _keyboard ?? HardwareKeyboard.instance;

  static final Set<LogicalKeyboardKey> _both = {
    LogicalKeyboardKey.audioVolumeUp,
    LogicalKeyboardKey.audioVolumeDown,
  };

  bool _pressed(KeyEvent event) {
    if (event is! KeyDownEvent || !_both.contains(event.logicalKey)) {
      return false;
    }
    // One may add or remove another from inside its call.
    for (final listener in [..._listeners.reversed]) {
      if (_listeners.contains(listener) && listener()) return true;
    }
    return false;
  }
}

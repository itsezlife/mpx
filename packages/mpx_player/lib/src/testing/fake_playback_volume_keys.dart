import 'package:mpx_player/src/shared/playback_volume_keys.dart';

/// The [PlaybackVolumeKeys] a test presses.
final class FakePlaybackVolumeKeys implements PlaybackVolumeKeys {
  /// Creates keys nobody listens to.
  FakePlaybackVolumeKeys();

  final List<PlaybackVolumeKeyListener> _listeners = [];

  /// Whether anybody listens.
  bool get isHeard => _listeners.isNotEmpty;

  /// Presses a key once; whether a listener used the press.
  bool press() => [..._listeners.reversed].any(
    (listener) => _listeners.contains(listener) && listener(),
  );

  @override
  void addListener(PlaybackVolumeKeyListener listener) =>
      _listeners.add(listener);

  @override
  void removeListener(PlaybackVolumeKeyListener listener) =>
      _listeners.remove(listener);
}

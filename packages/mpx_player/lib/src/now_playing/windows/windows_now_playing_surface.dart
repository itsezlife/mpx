import 'package:mpx_player/src/now_playing/now_playing_surface.dart';
import 'package:mpx_player/src/now_playing/windows/windows_now_playing_surface_js.dart'
    if (dart.library.io) 'package:mpx_player/src/now_playing/windows/windows_now_playing_surface_vm.dart'
    as environment_specific;

/// The [NowPlayingSurface] of Windows: the system's media panel, the media keys
/// and a headset's buttons, through the system's media transport controls.
///
/// They have every control of the seam but the volume and an amount to skip by.
/// Which of them are there is the `NowPlayingPolicy`'s, whose preset has no
/// seek, repeat, shuffle and speed.
///
/// A click on the entry opens the app: the system activates a window of the
/// surface's that nobody sees, and the host brings its own to the front. The
/// panel calls the app by its executable's name and icon.
///
/// The device and its screen are kept awake by power requests.
abstract interface class WindowsNowPlayingSurface implements NowPlayingSurface {
  /// The surface of this device, or null when it does not run Windows.
  static WindowsNowPlayingSurface? open() =>
      environment_specific.$windowsNowPlayingSurface();
}

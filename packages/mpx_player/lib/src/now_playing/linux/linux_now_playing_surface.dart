import 'package:flutter/foundation.dart';
import 'package:mpx_player/src/now_playing/linux/linux_now_playing_surface_js.dart'
    if (dart.library.io) 'package:mpx_player/src/now_playing/linux/linux_now_playing_surface_vm.dart'
    as environment_specific;
import 'package:mpx_player/src/now_playing/now_playing_surface.dart';

/// Who the app is to the desktop's media controls.
@immutable
final class LinuxNowPlayingApp {
  /// Creates the app's names.
  const LinuxNowPlayingApp({
    required this.identity,
    this.desktopEntry,
    this.name,
    this.canRaise,
  });

  /// What its user calls it.
  final String identity;

  /// The name of its desktop file without the ending, for its icon; null when
  /// it has none.
  final String? desktopEntry;

  /// What it is called on the bus, behind the common beginning of all players;
  /// the name of its executable when null. A Flatpak and a Snap go by their id,
  /// since they may take no other. A second one that runs has its process id
  /// behind it.
  final String? name;

  /// Whether the app can come to the front by itself, so that opening it is
  /// offered. When null, where it runs under X11: under Wayland an app may not.
  final bool? canRaise;
}

/// The [NowPlayingSurface] of Linux: the desktop's media panel, the media keys
/// and a headset's buttons, through the media player interface (MPRIS) on the
/// session bus.
///
/// The bus has every control of the seam. Its "quit" ends the item and not the
/// app. An amount to skip by is always the desktop's own.
///
/// A picture in memory is written to a file of the user's runtime directory
/// while it is shown.
///
/// The app is kept awake by the desktop's portal, and so is the screen, or by
/// the desktop's screen saver service where it has no such portal. A desktop
/// with neither may fall asleep.
///
/// Without a session bus nothing is shown, and nothing fails.
abstract interface class LinuxNowPlayingSurface implements NowPlayingSurface {
  /// The surface of this device for [app], or null when it does not run Linux.
  static LinuxNowPlayingSurface? open(LinuxNowPlayingApp app) =>
      environment_specific.$linuxNowPlayingSurface(app);
}

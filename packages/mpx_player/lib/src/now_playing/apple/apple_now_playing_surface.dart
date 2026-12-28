import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_player/src/now_playing/channel_now_playing_surface.dart';
import 'package:mpx_player/src/now_playing/now_playing_command.dart';
import 'package:mpx_player/src/now_playing/now_playing_surface.dart';

/// The [NowPlayingSurface] of iOS and macOS: the lock screen, Control Center,
/// the media keys and a headset's buttons, through the system's info and
/// command centers.
///
/// Its system offers every control but the volume and opening the app, which the
/// system does by itself where it can. Which of them are there is the
/// `NowPlayingPolicy`'s.
///
/// A picture is scaled down to 640 pixels; one of a `NowPlayingCover.uri` is
/// fetched by the platform's own HTTP client, without the app's cookies and
/// headers.
///
/// What plays goes on behind other apps and with the screen locked by the app's
/// sound, which the arbiter keeps, and by the `audio` background mode the host
/// declares. Awake it keeps a Mac, and the screen of both.
///
/// The app has one entry there, so the surface attached last works, and any
/// before it shows and hears nothing more.
final class AppleNowPlayingSurface extends ChannelNowPlayingSurface {
  /// Creates the surface. The Flutter binding has to be there first.
  AppleNowPlayingSurface({
    @visibleForTesting
    MethodChannel channel = ChannelNowPlayingSurface.platform,
  }) : super(channel);

  /// The surface of this device, or null when it runs neither iOS nor macOS.
  static AppleNowPlayingSurface? open() => switch (defaultTargetPlatform) {
    TargetPlatform.iOS ||
    TargetPlatform.macOS when !kIsWeb => AppleNowPlayingSurface(),
    _ => null,
  };

  @override
  Set<NowPlayingControl> get controls => const {
    NowPlayingControl.playPause,
    NowPlayingControl.stop,
    NowPlayingControl.previous,
    NowPlayingControl.next,
    NowPlayingControl.seek,
    NowPlayingControl.skip,
    NowPlayingControl.repeat,
    NowPlayingControl.shuffle,
    NowPlayingControl.speed,
  };
}

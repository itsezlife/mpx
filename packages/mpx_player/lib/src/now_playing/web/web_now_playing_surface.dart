import 'package:mpx_player/src/now_playing/now_playing_surface.dart';
import 'package:mpx_player/src/now_playing/web/web_now_playing_surface_vm.dart'
    if (dart.library.js_interop) 'package:mpx_player/src/now_playing/web/web_now_playing_surface_js.dart'
    as environment_specific;

/// The [NowPlayingSurface] of a page: what the browser shows of it in its own
/// media controls and the system's, through the page's media session: the media
/// keys, a headset's buttons, a phone's lock screen.
///
/// It offers what this browser knows of play and pause, stop, previous, next, a
/// position and a skip. Repeat, shuffle, speed, volume and opening the app are
/// not the browser's to offer.
///
/// The browser fetches the picture of a `NowPlayingCover.uri` by itself; one of
/// a `NowPlayingCover.file` is not shown.
///
/// What plays keeps its tab alive. The screen is kept on where the browser gives
/// a page that; it does so only while the page is seen.
///
/// Of several tabs each has its own, and the browser picks the one it shows. A
/// page has one media session, so the surface made last works, and any before
/// it shows and hears nothing more. While nothing is shown the browser may still
/// show an entry of its own for a page that sounds, and its buttons act on the
/// page's element; a shared player follows them.
abstract interface class WebNowPlayingSurface implements NowPlayingSurface {
  /// The surface of this page, or null off the web and in a browser without
  /// media sessions.
  static WebNowPlayingSurface? inBrowser() =>
      environment_specific.$webNowPlayingSurface();
}

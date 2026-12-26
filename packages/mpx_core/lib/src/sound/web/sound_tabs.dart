import 'package:mpx_core/src/sound/web/sound_tabs_vm.dart'
    if (dart.library.js_interop) 'package:mpx_core/src/sound/web/sound_tabs_js.dart'
    as environment_specific;

/// The app's other tabs and windows in this browser, as far as sound goes, and
/// what the browser says about a start.
///
/// A port: `WebSoundHands` holds the rules, an implementation only what the
/// browser's API needs.
abstract interface class SoundTabs {
  /// The tabs that speak on [channel], or null off the web.
  static SoundTabs? inBrowser(String channel) =>
      environment_specific.$soundTabs(channel);

  /// Tells the other tabs that this one started.
  void tellStart();

  /// Calls [listener] each time another tab started; null for no longer.
  /// Never for this tab's own start.
  set onStart(void Function()? listener);

  /// Whether the browser lets this page start a sound now. True where the
  /// browser does not say.
  bool get allowsStart;

  /// Stops telling and listening. Idempotent.
  void close();
}

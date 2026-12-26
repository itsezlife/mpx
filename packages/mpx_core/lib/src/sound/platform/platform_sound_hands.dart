import 'package:mpx_core/src/sound/device/desktop_sound_hands.dart';
import 'package:mpx_core/src/sound/sound_hands.dart';
import 'package:mpx_core/src/sound/web/web_sound_hands.dart';

/// The [SoundHands] of the platform the app runs on.
abstract final class PlatformSoundHands {
  /// The hands of this platform with their defaults, or null where there are
  /// none yet: the web, Windows and Linux have them. Call it once per app: the
  /// arbiter owns what it gets.
  ///
  /// A host that wants other than the defaults, or the desktop's
  /// [DesktopSoundHands.layer], creates the platform's own with
  /// [WebSoundHands.inBrowser] or [DesktopSoundHands.open].
  static SoundHands? forPlatform() =>
      WebSoundHands.inBrowser() ?? DesktopSoundHands.open();
}

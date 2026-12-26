import 'package:mpx_core/src/sound/android/android_sound_hands.dart';
import 'package:mpx_core/src/sound/apple/apple_sound_hands.dart';
import 'package:mpx_core/src/sound/device/desktop_sound_hands.dart';
import 'package:mpx_core/src/sound/sound_hands.dart';
import 'package:mpx_core/src/sound/web/web_sound_hands.dart';

/// The [SoundHands] of the platform the app runs on.
abstract final class PlatformSoundHands {
  /// The hands of this platform with their defaults, or null where there are
  /// none: a desktop app built without the device layer. Call it once per app:
  /// the arbiter owns what it gets.
  ///
  /// macOS has two: [DesktopSoundHands] in an app built with the device layer,
  /// else [AppleSoundHands].
  ///
  /// A host that wants other than the defaults, or the desktop's
  /// [DesktopSoundHands.layer], creates the platform's own with
  /// [WebSoundHands.inBrowser], [DesktopSoundHands.open],
  /// [AppleSoundHands.new] or [AndroidSoundHands.new].
  static SoundHands? forPlatform() =>
      WebSoundHands.inBrowser() ??
      DesktopSoundHands.open() ??
      AppleSoundHands.open() ??
      AndroidSoundHands.open();
}

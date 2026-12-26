import 'package:mpx_core/src/sound/sound_hands.dart';
import 'package:mpx_core/src/sound/web/web_sound_hands.dart';

/// The [SoundHands] of the platform the app runs on.
abstract final class PlatformSoundHands {
  /// The hands of this platform with their defaults, or null where there are
  /// none yet (everywhere but the web). Call it once per app: the arbiter owns
  /// what it gets.
  ///
  /// A host that wants other than the defaults creates the platform's own, as
  /// [WebSoundHands.inBrowser].
  static SoundHands? forPlatform() => WebSoundHands.inBrowser();
}

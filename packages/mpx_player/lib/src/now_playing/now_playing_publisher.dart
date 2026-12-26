import 'package:mpx_player/src/now_playing/now_playing_details.dart';
import 'package:mpx_player/src/now_playing/now_playing_policy.dart';
import 'package:mpx_player/src/now_playing/now_playing_surface.dart';
import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/shared_player.dart';

/// Shows what a [SharedPlayer] plays in the system's media controls, and brings
/// their commands back to it.
final class NowPlayingPublisher {
  /// Creates the app's publisher.
  NowPlayingPublisher({
    required SharedPlayer player,
    required NowPlayingSurface surface,
    required NowPlayingLookup detailsOf,
    this.policy = const NowPlayingPolicy(),
    void Function(PlaybackItem item)? onOpen,
    Duration Function()? clock,
  });

  /// Its choices.
  final NowPlayingPolicy policy;

  /// Says whether the app is locked.
  void setLocked({required bool locked}) {}

  /// Takes the entry away for good.
  void dispose() {}
}

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_player/src/now_playing/android/android_now_playing_look.dart';
import 'package:mpx_player/src/now_playing/channel_now_playing_surface.dart';
import 'package:mpx_player/src/now_playing/now_playing_command.dart';
import 'package:mpx_player/src/now_playing/now_playing_state.dart';
import 'package:mpx_player/src/now_playing/now_playing_surface.dart';

/// The [NowPlayingSurface] of Android: one media session for the whole life of
/// the app, its entry in the notifications, on the lock screen and in the
/// system's media controls, and the service that keeps the app playing out of
/// its user's sight.
///
/// The app declares the service, `dev.mpx.player.MpxPlaybackService`, and its
/// permissions in its manifest; the README has them. Without them the entry is
/// shown while the system lets the app live, and nothing keeps it awake.
///
/// The service is in the foreground while a state names [NowPlayingWake.app],
/// and for [AndroidNowPlayingLook.staysFor] after a pause. The surface attached
/// last works; any before it shows and hears nothing more.
///
/// The system stops nothing by itself here: the pause of a call or a pulled
/// headset is the sound arbiter's.
final class AndroidNowPlayingSurface extends ChannelNowPlayingSurface {
  /// Creates the surface. The Flutter binding has to be there first.
  AndroidNowPlayingSurface({
    this.look = const AndroidNowPlayingLook(),
    @visibleForTesting
    MethodChannel channel = ChannelNowPlayingSurface.platform,
  }) : super(channel);

  /// The surface of this device, or null when it does not run Android.
  static AndroidNowPlayingSurface? open({
    AndroidNowPlayingLook look = const AndroidNowPlayingLook(),
  }) => !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? AndroidNowPlayingSurface(look: look)
      : null;

  /// How its entry looks.
  final AndroidNowPlayingLook look;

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
    NowPlayingControl.open,
  };

  @override
  Map<String, Object?> get opening {
    final words = look.words;
    return {
      'channelId': look.channelId,
      'icon': look.icon,
      'buttons': [for (final button in look.buttons) button.name],
      'compactButtons': [for (final button in look.compactButtons) button.name],
      'staysFor': look.staysFor.inMicroseconds,
      'words': {
        'channel': words.channel,
        'play': words.play,
        'pause': words.pause,
        'stop': words.stop,
        'previous': words.previous,
        'next': words.next,
        'back': words.back,
        'forward': words.forward,
        'shuffle': words.shuffle,
        'repeat': words.repeat,
      },
    };
  }

  @override
  Map<String, Object?> detailsOf(NowPlayingState$Shown state) => {
    'id': '${state.item.key.owner}/${state.item.key.id}',
    'isLoading': state.status == NowPlayingStatus.loading,
  };

  @override
  Future<void> heard(MethodCall call) async {
    await super.heard(call);
    // The new state is told in microtasks of its own; the platform reads it as
    // this answer comes.
    await Future<void>.delayed(Duration.zero);
  }
}

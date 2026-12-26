import 'package:flutter/foundation.dart';
import 'package:mpx_player/src/now_playing/now_playing_command.dart';

/// How the entry of an `AndroidNowPlayingSurface` looks and how long it holds
/// its service: the notification, and what the system draws of it on the lock
/// screen and in its media controls.
///
/// From Android 13 on the system draws the entry by itself; there [buttons] says
/// which there are and in what order those beside play, previous and next come.
@immutable
final class AndroidNowPlayingLook {
  /// Creates a look; the default has all five buttons of a song.
  const AndroidNowPlayingLook({
    this.channelId = 'dev.mpx.now_playing',
    this.icon,
    this.buttons = const [
      NowPlayingControl.shuffle,
      NowPlayingControl.previous,
      NowPlayingControl.playPause,
      NowPlayingControl.next,
      NowPlayingControl.repeat,
    ],
    this.compactButtons = const {
      NowPlayingControl.previous,
      NowPlayingControl.playPause,
      NowPlayingControl.next,
    },
    this.words = const AndroidNowPlayingWords(),
    this.staysFor = const Duration(minutes: 10),
  });

  /// The notification channel, made by the surface unless the app has it
  /// already.
  final String channelId;

  /// The small icon: the name of a drawable of the app, of one colour. Null for
  /// a note.
  final String? icon;

  /// The buttons, in their order; those that are not offered are left out. Of
  /// the controls, seek, speed, volume and open have none.
  final List<NowPlayingControl> buttons;

  /// The buttons a folded notification keeps, three at most.
  final Set<NowPlayingControl> compactButtons;

  /// What it says besides the item's own texts.
  final AndroidNowPlayingWords words;

  /// How long the service stays in the foreground after a pause, so that the
  /// item can be played on from the lock screen. The entry stays after it, for
  /// as long as the system keeps the app. Zero for not at all.
  final Duration staysFor;
}

/// What an [AndroidNowPlayingLook] says, in its user's language.
@immutable
final class AndroidNowPlayingWords {
  /// Creates the words; the default is English.
  const AndroidNowPlayingWords({
    this.channel = 'Playback',
    this.play = 'Play',
    this.pause = 'Pause',
    this.stop = 'Stop',
    this.previous = 'Previous',
    this.next = 'Next',
    this.back = 'Back',
    this.forward = 'Forward',
    this.shuffle = 'Shuffle',
    this.repeat = 'Repeat',
  });

  /// The name of the notification channel, in the system's settings.
  final String channel;

  /// The button that plays.
  final String play;

  /// The button that pauses.
  final String pause;

  /// The button that ends the item.
  final String stop;

  /// The button to the item before.
  final String previous;

  /// The button to the item after.
  final String next;

  /// The button that skips back.
  final String back;

  /// The button that skips on.
  final String forward;

  /// The button of the shuffle.
  final String shuffle;

  /// The button of what repeats.
  final String repeat;
}

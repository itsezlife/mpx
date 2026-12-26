import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_player/src/now_playing/android/android_now_playing_look.dart';
import 'package:mpx_player/src/now_playing/now_playing_command.dart';
import 'package:mpx_player/src/now_playing/now_playing_details.dart';
import 'package:mpx_player/src/now_playing/now_playing_state.dart';
import 'package:mpx_player/src/now_playing/now_playing_surface.dart';
import 'package:mpx_player/src/shared/playback_queue.dart';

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
final class AndroidNowPlayingSurface implements NowPlayingSurface {
  /// Creates the surface. The Flutter binding has to be there first.
  AndroidNowPlayingSurface({
    this.look = const AndroidNowPlayingLook(),
    @visibleForTesting
    MethodChannel channel = const MethodChannel('dev.mpx.now_playing'),
  }) : _channel = channel;

  /// The surface of this device, or null when it does not run Android.
  static AndroidNowPlayingSurface? open({
    AndroidNowPlayingLook look = const AndroidNowPlayingLook(),
  }) => !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? AndroidNowPlayingSurface(look: look)
      : null;

  /// How its entry looks.
  final AndroidNowPlayingLook look;
  final MethodChannel _channel;

  static int _count = 0;
  final int _id = ++_count;
  NowPlayingCover? _cover;
  bool _isDisposed = false;
  NowPlayingCommandHandler? _onCommand;
  NowPlayingState _shown = const NowPlayingState.hidden();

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
  void attach(NowPlayingCommandHandler onCommand) {
    _onCommand = onCommand;
    _channel.setMethodCallHandler(_heard);
    final words = look.words;
    _tell('open', {
      'channelId': look.channelId,
      'icon': look.icon,
      'buttons': [for (final button in look.buttons) button.name],
      'compactButtons': [for (final button in look.compactButtons) button.name],
      'staysFor': look.staysFor.inMilliseconds,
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
    });
  }

  @override
  void show(NowPlayingState state) {
    if (_isDisposed) return;
    _shown = state;
    final cover = switch (state) {
      NowPlayingState$Hidden() => null,
      NowPlayingState$Shown(:final details) => details.cover,
    };
    // A picture is large: it goes over once, not with every pause.
    final isOther = cover != _cover;
    _cover = cover;
    _tell('show', {
      if (isOther)
        'cover': switch (cover) {
          null => null,
          NowPlayingCover$Bytes(:final bytes) => {'bytes': bytes},
          NowPlayingCover$File(:final path) => {'path': path},
          NowPlayingCover$Uri(:final uri) => {'uri': '$uri'},
        },
      'wakes': [for (final wake in state.wakes) wake.name],
      'shown': switch (state) {
        NowPlayingState$Hidden() => null,
        NowPlayingState$Shown(:final details) => {
          'id': '${state.item.key.owner}/${state.item.key.id}',
          'title': details.title,
          'performer': details.performer,
          'album': details.album,
          'status': state.status.name,
          'position': state.position.inMilliseconds,
          'duration': state.duration?.inMilliseconds,
          'speed': state.speed,
          'controls': [for (final control in state.controls) control.name],
          'skipBy': state.skipBy.inMilliseconds,
          'repeat': state.repeat.name,
          'isShuffled': state.isShuffled,
        },
      },
    });
  }

  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _tell('close');
  }

  Future<void> _heard(MethodCall call) async {
    if (call.arguments case {
      'surface': final int id,
      'name': final String name,
    } when id == _id && !_isDisposed) {
      final command = _commandOf(name, (call.arguments as Map)['value']);
      // Its button may have gone while it was on its way.
      if (_shown case NowPlayingState$Shown(
        :final controls,
      ) when controls.contains(command?.control)) {
        _onCommand?.call(command!);
      }
      // The new state is told in microtasks of its own; the platform reads it
      // as this answer comes.
      await Future<void>.delayed(Duration.zero);
    }
  }

  NowPlayingCommand? _commandOf(String name, Object? value) =>
      switch ((name, value)) {
        ('play', _) => const NowPlayingCommand.play(),
        ('pause', _) => const NowPlayingCommand.pause(),
        ('stop', _) => const NowPlayingCommand.stop(),
        ('previous', _) => const NowPlayingCommand.previous(),
        ('next', _) => const NowPlayingCommand.next(),
        ('seekTo', final int ms) => NowPlayingCommand.seekTo(
          Duration(milliseconds: ms),
        ),
        ('skip', final int ms) => NowPlayingCommand.skip(
          Duration(milliseconds: ms),
        ),
        ('setRepeat', final String repeat) => NowPlayingCommand.setRepeat(
          PlaybackRepeat.values.byName(repeat),
        ),
        ('setShuffled', final bool shuffled) => NowPlayingCommand.setShuffled(
          shuffled: shuffled,
        ),
        ('setSpeed', final double speed) => NowPlayingCommand.setSpeed(
          _offered(speed),
        ),
        ('open', _) => const NowPlayingCommand.open(),
        _ => null,
      };

  // The system keeps speeds in single precision: 1.2 comes back as another.
  double _offered(double speed) => switch (_shown) {
    NowPlayingState$Shown(:final speeds) => speeds.firstWhere(
      (offered) => (offered - speed).abs() < 0.001,
      orElse: () => speed,
    ),
    NowPlayingState$Hidden() => speed,
  };

  void _tell(String method, [Map<String, Object?>? arguments]) =>
      unawaited(_call(method, {...?arguments, 'surface': _id}));

  Future<void> _call(String method, Map<String, Object?> arguments) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // An app without the plugin's platform side has no controls to show in.
    }
  }
}

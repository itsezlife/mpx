import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_player/src/now_playing/now_playing_command.dart';
import 'package:mpx_player/src/now_playing/now_playing_details.dart';
import 'package:mpx_player/src/now_playing/now_playing_state.dart';
import 'package:mpx_player/src/now_playing/now_playing_surface.dart';
import 'package:mpx_player/src/shared/playback_queue.dart';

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
final class AppleNowPlayingSurface implements NowPlayingSurface {
  /// Creates the surface. The Flutter binding has to be there first.
  AppleNowPlayingSurface({
    @visibleForTesting
    MethodChannel channel = const MethodChannel('dev.mpx.now_playing'),
  }) : _channel = channel;

  /// The surface of this device, or null when it runs neither iOS nor macOS.
  static AppleNowPlayingSurface? open() => switch (defaultTargetPlatform) {
    TargetPlatform.iOS ||
    TargetPlatform.macOS when !kIsWeb => AppleNowPlayingSurface(),
    _ => null,
  };

  static int _count = 0;

  final MethodChannel _channel;
  final int _id = ++_count;
  NowPlayingCommandHandler? _onCommand;
  NowPlayingState _shown = const NowPlayingState.hidden();
  NowPlayingCover? _cover;
  bool _isDisposed = false;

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

  @override
  void attach(NowPlayingCommandHandler onCommand) {
    _onCommand = onCommand;
    _channel.setMethodCallHandler(_heard);
    _tell('open');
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
      if (isOther) 'cover': _valuesOf(cover),
      'wakes': [for (final wake in state.wakes) wake.name],
      'shown': switch (state) {
        NowPlayingState$Hidden() => null,
        NowPlayingState$Shown(:final details) => {
          'title': details.title,
          'performer': details.performer,
          'album': details.album,
          'isPlaying': state.status == NowPlayingStatus.playing,
          'position': state.position.inMicroseconds,
          'duration': state.duration?.inMicroseconds,
          'speed': state.speed,
          'controls': [for (final control in state.controls) control.name],
          'skipBy': state.skipBy.inMicroseconds,
          'speeds': state.speeds,
          'repeat': state.repeat.name,
          'isShuffled': state.isShuffled,
        },
      },
    });
  }

  static Map<String, Object?>? _valuesOf(NowPlayingCover? cover) =>
      switch (cover) {
        null => null,
        NowPlayingCover$Bytes(:final bytes) => {'bytes': bytes},
        NowPlayingCover$File(:final path) => {'path': path},
        NowPlayingCover$Uri(:final uri) => {'uri': '$uri'},
      };

  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _onCommand = null;
    _tell('close');
  }

  Future<void> _heard(MethodCall call) async {
    if (call.arguments case {
      'surface': final int id,
      'name': final String name,
    } when id == _id && !_isDisposed) {
      final command = switch ((name, (call.arguments as Map)['value'])) {
        ('play', _) => const NowPlayingCommand.play(),
        ('pause', _) => const NowPlayingCommand.pause(),
        ('toggle', _) => const NowPlayingCommand.toggle(),
        ('stop', _) => const NowPlayingCommand.stop(),
        ('previous', _) => const NowPlayingCommand.previous(),
        ('next', _) => const NowPlayingCommand.next(),
        ('seekTo', final int us) => NowPlayingCommand.seekTo(
          Duration(microseconds: us),
        ),
        ('skip', final int us) => NowPlayingCommand.skip(
          Duration(microseconds: us),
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
        _ => null,
      };
      // Its button may have gone while it was on its way.
      if (_shown case NowPlayingState$Shown(
        :final controls,
      ) when controls.contains(command?.control)) {
        _onCommand?.call(command!);
      }
    }
  }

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
      // An app without the plugin's native side has no controls to show in.
    }
  }
}

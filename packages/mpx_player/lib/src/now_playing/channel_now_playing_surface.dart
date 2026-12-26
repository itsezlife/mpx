import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_player/src/now_playing/now_playing_command.dart';
import 'package:mpx_player/src/now_playing/now_playing_details.dart';
import 'package:mpx_player/src/now_playing/now_playing_state.dart';
import 'package:mpx_player/src/now_playing/now_playing_surface.dart';
import 'package:mpx_player/src/shared/playback_queue.dart';

/// A surface whose platform side is the plugin's, behind one method channel:
/// states go over it whole, commands come back by name.
///
/// The platform side has one entry, so the surface attached last works, and any
/// before it shows and hears nothing more.
abstract base class ChannelNowPlayingSurface implements NowPlayingSurface {
  /// Creates a surface over [channel].
  ChannelNowPlayingSurface(this._channel);

  /// The channel of the plugin's platform side.
  static const MethodChannel platform = MethodChannel('dev.mpx.now_playing');

  static int _count = 0;

  final MethodChannel _channel;
  final int _id = ++_count;
  NowPlayingCommandHandler? _onCommand;
  NowPlayingState _shown = const NowPlayingState.hidden();
  NowPlayingCover? _cover;
  bool _isDisposed = false;

  /// What the platform side is told besides as the surface is attached.
  @protected
  Map<String, Object?> get opening => const {};

  /// What the platform side is told of [state] besides.
  @protected
  Map<String, Object?> detailsOf(NowPlayingState$Shown state) => const {};

  @override
  void attach(NowPlayingCommandHandler onCommand) {
    _onCommand = onCommand;
    _channel.setMethodCallHandler(heard);
    tell('open', opening);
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
    tell('show', {
      if (isOther) 'cover': valuesOf(cover),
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
          ...detailsOf(state),
        },
      },
    });
  }

  /// What the platform side takes for [cover].
  @protected
  static Map<String, Object?>? valuesOf(NowPlayingCover? cover) =>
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
    tell('close');
  }

  /// Whether the platform side means this surface with [call].
  @protected
  bool isMeant(MethodCall call) =>
      !_isDisposed && (call.arguments as Map)['surface'] == _id;

  /// Tells the platform side [method].
  @protected
  void tell(String method, [Map<String, Object?>? arguments]) =>
      unawaited(_call(method, {...?arguments, 'surface': _id}));

  /// Takes [call], a command of the platform side.
  @protected
  Future<Object?> heard(MethodCall call) async {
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
        ('open', _) => const NowPlayingCommand.open(),
        _ => null,
      };
      // Its button may have gone while it was on its way.
      if (_shown case NowPlayingState$Shown(
        :final controls,
      ) when controls.contains(command?.control)) {
        _onCommand?.call(command!);
      }
    }
    return null;
  }

  // The system keeps speeds in single precision: 1.2 comes back as another.
  double _offered(double speed) => switch (_shown) {
    NowPlayingState$Shown(:final speeds) => speeds.firstWhere(
      (offered) => (offered - speed).abs() < 0.001,
      orElse: () => speed,
    ),
    NowPlayingState$Hidden() => speed,
  };

  Future<void> _call(String method, Map<String, Object?> arguments) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // An app without the plugin's platform side has no controls to show in.
    }
  }
}

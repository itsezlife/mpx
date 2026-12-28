import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';
import 'package:mpx_player/src/now_playing/linux/linux_now_playing_surface.dart';
import 'package:mpx_player/src/now_playing/linux/linux_wakes.dart';
import 'package:mpx_player/src/now_playing/linux/mpris_cover.dart';
import 'package:mpx_player/src/now_playing/linux/mpris_object.dart';
import 'package:mpx_player/src/now_playing/linux/settling.dart';
import 'package:mpx_player/src/now_playing/now_playing_command.dart';
import 'package:mpx_player/src/now_playing/now_playing_state.dart';
import 'package:mpx_player/src/now_playing/now_playing_surface.dart';

/// The surface of this device.
LinuxNowPlayingSurface? $linuxNowPlayingSurface(LinuxNowPlayingApp app) =>
    Platform.isLinux ? LinuxNowPlayingSurface$VM(app) : null;

/// The [LinuxNowPlayingSurface] over a session bus.
///
/// The player is on the bus while something is shown, and its name with it.
final class LinuxNowPlayingSurface$VM implements LinuxNowPlayingSurface {
  /// Creates the surface of [_app]; the rest is for tests.
  LinuxNowPlayingSurface$VM(
    this._app, {
    @visibleForTesting DBusClient Function() connect = DBusClient.session,
    @visibleForTesting Map<String, String>? environment,
    @visibleForTesting Duration Function()? clock,
  }) : _connect = connect,
       _environment = environment ?? Platform.environment,
       _clock = clock ?? _elapsedOf(Stopwatch()..start());

  static Duration Function() _elapsedOf(Stopwatch watch) =>
      () => watch.elapsed;

  final LinuxNowPlayingApp _app;
  final DBusClient Function() _connect;
  final Map<String, String> _environment;
  final Duration Function() _clock;
  late final MprisCover _cover = MprisCover(_environment);
  late final Settling _entry = Settling(_settle);
  // A portal may take its time: the entry does not wait for it.
  late final LinuxWakes _wakes = LinuxWakes(() => _client, _app.identity);
  NowPlayingCommandHandler? _onCommand;
  NowPlayingState _state = const NowPlayingState.hidden();
  Duration _shownAt = Duration.zero;
  bool _isDisposed = false;

  // Not before there is something to show.
  DBusClient? _connected;
  MprisObject? _object;
  String? _name;

  DBusClient get _client => _connected ??= _connect();

  /// Ends once the bus knows what was shown last.
  @visibleForTesting
  Future<void> get settled =>
      Future.wait([_entry.settled, _wakes.settled]).then((_) {});

  @override
  late final Set<NowPlayingControl> controls = {
    for (final control in NowPlayingControl.values)
      if (control != NowPlayingControl.open || _canRaise) control,
  };

  // An app of Wayland cannot bring itself to the front.
  bool get _canRaise =>
      _app.canRaise ??
      (_environment['WAYLAND_DISPLAY'] == null ||
          (_environment['GDK_BACKEND']?.startsWith('x11') ?? false));

  @override
  void attach(NowPlayingCommandHandler onCommand) => _onCommand = onCommand;

  @override
  void show(NowPlayingState state) {
    if (_isDisposed) return;
    _state = state;
    _shownAt = _clock();
    if (state is NowPlayingState$Shown) _object?.show(state, at: _shownAt);
    _entry.ask();
    _wakes.keep(state.wakes);
  }

  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _onCommand = null;
    _state = const NowPlayingState.hidden();
    _entry.ask();
    _wakes.keep(const {});
    settled.then((_) => _connected?.close()).ignore();
  }

  Future<void> _settle() async {
    final state = _state;
    await _cover.prepare(switch (state) {
      NowPlayingState$Shown(:final details) => details.cover,
      NowPlayingState$Hidden() => null,
    });
    switch (state) {
      case NowPlayingState$Shown() when _object == null:
        await _enter(_client, state);
      case NowPlayingState$Shown():
        await _object?.tell();
      case NowPlayingState$Hidden():
        await _leave();
    }
  }

  Future<void> _enter(DBusClient client, NowPlayingState$Shown state) async {
    final object = MprisObject(
      app: _app,
      cover: _cover,
      clock: _clock,
      onCommand: (command) => _onCommand?.call(command) ?? false,
      state: state,
      at: _shownAt,
    );
    await client.registerObject(object);
    for (final name in [_ownName, '$_ownName.instance$pid']) {
      final reply = await client.requestName(
        name,
        flags: {DBusRequestNameFlag.doNotQueue},
      );
      if (reply == DBusRequestNameReply.exists) continue;
      _name = name;
      break;
    }
    _object = object;
    // It may have moved on meanwhile.
    if (_state case final NowPlayingState$Shown state) {
      object.show(state, at: _shownAt);
    }
  }

  late final String _ownName = [
    MprisObject.base,
    for (final part in _givenName.split('.'))
      // A part has no other characters, and begins with no digit.
      part
          .replaceAll(RegExp('[^A-Za-z0-9_-]'), '_')
          .replaceFirst(RegExp(r'^(?=\d|$)'), '_'),
  ].join('.');

  String get _givenName =>
      _environment['FLATPAK_ID'] ??
      _environment['SNAP_INSTANCE_NAME'] ??
      _app.name ??
      File(Platform.resolvedExecutable).uri.pathSegments.last;

  Future<void> _leave() async {
    final name = _name;
    final object = _object;
    _name = null;
    _object = null;
    if (name != null) await _client.releaseName(name);
    if (object != null) await _client.unregisterObject(object);
  }
}

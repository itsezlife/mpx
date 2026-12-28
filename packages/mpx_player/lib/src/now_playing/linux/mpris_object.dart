import 'package:dbus/dbus.dart';
import 'package:mpx_player/src/now_playing/linux/linux_now_playing_surface.dart';
import 'package:mpx_player/src/now_playing/linux/mpris_cover.dart';
import 'package:mpx_player/src/now_playing/now_playing_command.dart';
import 'package:mpx_player/src/now_playing/now_playing_state.dart';
import 'package:mpx_player/src/now_playing/now_playing_surface.dart';
import 'package:mpx_player/src/shared/playback_queue.dart';

/// The app's media player on the bus: answers with the state shown last, and
/// turns calls into commands.
final class MprisObject extends DBusObject {
  /// Creates the player of [app], which shows [state] as of [at].
  ///
  /// [clock] tells the time since any moment, [onCommand] takes the commands of
  /// the state's controls.
  MprisObject({
    required LinuxNowPlayingApp app,
    required MprisCover cover,
    required Duration Function() clock,
    required NowPlayingCommandHandler onCommand,
    required NowPlayingState$Shown state,
    required Duration at,
  }) : _app = app,
       _cover = cover,
       _clock = clock,
       _onCommand = onCommand,
       _shown = state,
       _shownAt = at,
       super(DBusObjectPath('/org/mpris/MediaPlayer2')) {
    _told = _telling;
    _counted = (
      track: _track,
      position: _shown.position,
      at: _shownAt,
      rate: _shown.rate,
    );
  }

  /// How the bus names of all players begin.
  static const String base = 'org.mpris.MediaPlayer2';
  static const String _player = '$base.Player';
  static const String _positionName = 'Position';

  // Two clocks and a way over the bus.
  static const Duration _slack = Duration(milliseconds: 100);

  static const Map<PlaybackRepeat, String> _loops = {
    PlaybackRepeat.off: 'None',
    PlaybackRepeat.one: 'Track',
    PlaybackRepeat.all: 'Playlist',
  };

  final LinuxNowPlayingApp _app;
  final MprisCover _cover;
  final Duration Function() _clock;
  final NowPlayingCommandHandler _onCommand;

  // What the clients of the bus know, by interface.
  late Map<String, Map<String, DBusValue>> _told;

  // Where the clients take the item to be: they count on by themselves.
  late ({int track, Duration position, Duration at, double rate}) _counted;

  NowPlayingState$Shown _shown;
  Duration _shownAt;
  int _track = 0;

  /// Answers with [state], which is as of [at], from now on.
  void show(NowPlayingState$Shown state, {required Duration at}) {
    if (state.item.key != _shown.item.key) _track++;
    _shown = state;
    _shownAt = at;
  }

  /// Tells the bus what changed since it was told last.
  Future<void> tell() async {
    final before = _told;
    final now = _told = _telling;
    for (final MapEntry(key: interface, value: properties) in now.entries) {
      final known = before[interface]!;
      final changed = {
        for (final MapEntry(key: name, :value) in properties.entries)
          if (known[name] != value) name: value,
      };
      final gone = [
        for (final name in known.keys)
          if (!properties.containsKey(name)) name,
      ];
      if (changed.isEmpty && gone.isEmpty) continue;
      await emitPropertiesChanged(
        interface,
        changedProperties: changed,
        invalidatedProperties: gone,
      );
    }
    await _tellPosition();
  }

  Future<void> _tellPosition() async {
    final (:track, :position, :at, :rate) = _counted;
    final now = _clock();
    final expected = track == _track
        ? _within(position + (now - at) * rate)
        : Duration.zero;
    final actual = _position;
    final isJump = (actual - expected).abs() > _slack;
    _counted = (
      track: _track,
      position: isJump ? actual : expected,
      at: now,
      rate: _shown.rate,
    );
    if (isJump) {
      await emitSignal(_player, 'Seeked', [DBusInt64(actual.inMicroseconds)]);
    }
  }

  Map<String, Map<String, DBusValue>> get _telling => {
    base: _properties,
    _player: _playerProperties..remove(_positionName),
  };

  // The bus asks for it when it wants it, and is not told while it goes on.
  Duration get _position =>
      _within(_shown.position + (_clock() - _shownAt) * _shown.rate);

  Duration _within(Duration position) => switch (_shown.duration) {
    final duration? when position > duration => duration,
    _ => position,
  };

  // The bus has one flag for both.
  NowPlayingCommand _skip(Duration amount) {
    if (_offers(NowPlayingControl.skip)) return NowPlayingCommand.skip(amount);
    final to = _position + amount;
    return NowPlayingCommand.seekTo(
      to.isNegative ? Duration.zero : _within(to),
    );
  }

  bool _isInside(int position) =>
      position >= 0 &&
      position <= (_shown.duration?.inMicroseconds ?? position);

  bool _offers(NowPlayingControl control) => _shown.controls.contains(control);

  // A button may be pressed that is not offered, and one that has just gone.
  void _send(NowPlayingCommand command) {
    if (_offers(command.control)) _onCommand(command);
  }

  Map<String, DBusValue> get _properties => {
    'CanQuit': DBusBoolean(_offers(NowPlayingControl.stop)),
    'CanRaise': DBusBoolean(_offers(NowPlayingControl.open)),
    'HasTrackList': const DBusBoolean(false),
    'Identity': DBusString(_app.identity),
    if (_app.desktopEntry case final entry?) 'DesktopEntry': DBusString(entry),
    'SupportedUriSchemes': DBusArray.string(const []),
    'SupportedMimeTypes': DBusArray.string(const []),
  };

  Map<String, DBusValue> get _playerProperties {
    final playPause = DBusBoolean(_offers(NowPlayingControl.playPause));
    final speeds = [
      1.0,
      _shown.speed,
      if (_offers(NowPlayingControl.speed)) ..._shown.speeds,
    ]..sort();
    return {
      'PlaybackStatus': DBusString(
        _shown.status == NowPlayingStatus.playing ? 'Playing' : 'Paused',
      ),
      // A panel has a button for those that are there.
      if (_offers(NowPlayingControl.repeat))
        'LoopStatus': DBusString(_loops[_shown.repeat]!),
      if (_offers(NowPlayingControl.shuffle))
        'Shuffle': DBusBoolean(_shown.isShuffled),
      'Rate': DBusDouble(_shown.speed),
      'MinimumRate': DBusDouble(speeds.first),
      'MaximumRate': DBusDouble(speeds.last),
      'Metadata': DBusDict.stringVariant(_metadata),
      'Volume': DBusDouble(_shown.volume ?? 1),
      _positionName: DBusInt64(_position.inMicroseconds),
      'CanGoNext': DBusBoolean(_offers(NowPlayingControl.next)),
      'CanGoPrevious': DBusBoolean(_offers(NowPlayingControl.previous)),
      'CanPlay': playPause,
      'CanPause': playPause,
      'CanSeek': DBusBoolean(
        _offers(NowPlayingControl.seek) || _offers(NowPlayingControl.skip),
      ),
      'CanControl': const DBusBoolean(true),
    };
  }

  DBusObjectPath get _trackId => DBusObjectPath('/dev/mpx/track/$_track');

  Map<String, DBusValue> get _metadata {
    final details = _shown.details;
    return {
      'mpris:trackid': _trackId,
      if (_shown.duration case final duration?)
        'mpris:length': DBusInt64(duration.inMicroseconds),
      'xesam:title': DBusString(details.title),
      if (details.performer case final performer?)
        'xesam:artist': DBusArray.string([performer]),
      if (details.album case final album?) 'xesam:album': DBusString(album),
      if (_cover.addressOf(details.cover) case final address?)
        'mpris:artUrl': DBusString(address),
    };
  }

  Map<String, DBusValue>? _propertiesOf(String interface) =>
      switch (interface) {
        base => _properties,
        _player => _playerProperties,
        _ => null,
      };

  static const Set<String> _written = {
    'LoopStatus',
    'Shuffle',
    'Rate',
    'Volume',
  };

  @override
  List<DBusIntrospectInterface> introspect() {
    DBusIntrospectMethod method(
      String name, [
      Map<String, String> arguments = const {},
    ]) => DBusIntrospectMethod(
      name,
      args: [
        for (final MapEntry(key: name, value: type) in arguments.entries)
          DBusIntrospectArgument(
            DBusSignature(type),
            DBusArgumentDirection.in_,
            name: name,
          ),
      ],
    );
    List<DBusIntrospectProperty> of(Map<String, DBusValue> properties) => [
      for (final MapEntry(key: name, :value) in properties.entries)
        DBusIntrospectProperty(
          name,
          value.signature,
          access: _written.contains(name)
              ? DBusPropertyAccess.readwrite
              : DBusPropertyAccess.read,
        ),
    ];
    return [
      DBusIntrospectInterface(
        base,
        methods: [method('Raise'), method('Quit')],
        properties: of(_properties),
      ),
      DBusIntrospectInterface(
        _player,
        methods: [
          method('Next'),
          method('Previous'),
          method('Pause'),
          method('PlayPause'),
          method('Stop'),
          method('Play'),
          method('Seek', {'Offset': 'x'}),
          method('SetPosition', {'TrackId': 'o', 'Position': 'x'}),
          method('OpenUri', {'Uri': 's'}),
        ],
        signals: [
          DBusIntrospectSignal(
            'Seeked',
            args: [
              DBusIntrospectArgument(
                DBusSignature('x'),
                DBusArgumentDirection.out,
                name: 'Position',
              ),
            ],
          ),
        ],
        properties: of(_playerProperties),
      ),
    ];
  }

  @override
  Future<DBusMethodResponse> getProperty(String interface, String name) async =>
      switch (_propertiesOf(interface)?[name]) {
        null => DBusMethodErrorResponse.unknownProperty(),
        final value => DBusGetPropertyResponse(value),
      };

  @override
  Future<DBusMethodResponse> getAllProperties(String interface) async =>
      switch (_propertiesOf(interface)) {
        null => DBusMethodErrorResponse.unknownInterface(),
        final properties => DBusGetAllPropertiesResponse(properties),
      };

  @override
  Future<DBusMethodResponse> setProperty(
    String interface,
    String name,
    DBusValue value,
  ) async {
    final command = switch ((name, value)) {
      _ when interface != _player => null,
      ('LoopStatus', DBusString(value: final loop)) => switch (_loops.entries
          .where((entry) => entry.value == loop)
          .firstOrNull) {
        null => null,
        final entry => NowPlayingCommand.setRepeat(entry.key),
      },
      ('Shuffle', DBusBoolean(:final value)) => NowPlayingCommand.setShuffled(
        shuffled: value,
      ),
      ('Rate', DBusDouble(value: 0)) => const NowPlayingCommand.pause(),
      ('Rate', DBusDouble(:final value)) => NowPlayingCommand.setSpeed(value),
      ('Volume', DBusDouble(:final value)) => NowPlayingCommand.setVolume(
        value.clamp(0, 1),
      ),
      _ => null,
    };
    if (command == null) return DBusMethodErrorResponse.invalidArgs();
    if (!_offers(command.control)) {
      return DBusMethodErrorResponse.propertyReadOnly();
    }
    _send(command);
    return DBusMethodSuccessResponse();
  }

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall methodCall) async {
    final command = switch ((
      methodCall.interface,
      methodCall.name,
      methodCall.values,
    )) {
      (base, 'Raise', _) => const NowPlayingCommand.open(),
      // The app goes on: a player that is there with its item is what ends.
      (base, 'Quit', _) ||
      (_player, 'Stop', _) => const NowPlayingCommand.stop(),
      (_player, 'Play', _) => const NowPlayingCommand.play(),
      (_player, 'Pause', _) => const NowPlayingCommand.pause(),
      (_player, 'PlayPause', _) => const NowPlayingCommand.toggle(),
      (_player, 'Next', _) => const NowPlayingCommand.next(),
      (_player, 'Previous', _) => const NowPlayingCommand.previous(),
      (_player, 'Seek', [DBusInt64(value: final offset)]) => _skip(
        Duration(microseconds: offset),
      ),
      (_player, 'SetPosition', [final track, DBusInt64(value: final to)]) =>
        // One of another item came late.
        track == _trackId && _isInside(to)
            ? NowPlayingCommand.seekTo(Duration(microseconds: to))
            : null,
      _ => null,
    };
    if (command == null) {
      return switch (methodCall.name) {
        'SetPosition' => DBusMethodSuccessResponse(),
        'OpenUri' => DBusMethodErrorResponse.notSupported(),
        _ => DBusMethodErrorResponse.unknownMethod(),
      };
    }
    // One that is not offered has no effect, and is no error.
    _send(command);
    return DBusMethodSuccessResponse();
  }
}

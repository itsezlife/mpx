import 'package:dbus/dbus.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

/// The media players on a session bus, as a desktop's media panel sees them.
final class BusPlayer {
  BusPlayer(this._client);

  static const String prefix = 'org.mpris.MediaPlayer2.';
  static const String base = 'org.mpris.MediaPlayer2';
  static const String player = 'org.mpris.MediaPlayer2.Player';

  final DBusClient _client;

  /// Whose names are on the bus.
  Future<List<String>> names() async => [
    for (final name in await _client.listNames())
      if (name.startsWith(prefix)) name.substring(prefix.length),
  ];

  DBusRemoteObject _of(String name) => DBusRemoteObject(
    _client,
    name: '$prefix$name',
    path: DBusObjectPath('/org/mpris/MediaPlayer2'),
  );

  Future<DBusRemoteObject?> get _only async => switch (await names()) {
    [] => null,
    [final name] => _of(name),
    final names => throw StateError('several players: $names'),
  };

  /// What the only player says of [interface]; null without one.
  Future<Map<String, DBusValue>?> properties([
    String interface = player,
  ]) async => (await _only)?.getAllProperties(interface);

  /// What the only player says it has.
  Future<List<DBusIntrospectInterface>> introspect() async =>
      (await (await _only)!.introspect()).interfaces;

  Future<void> call(
    String method, [
    List<DBusValue> values = const [],
    String interface = player,
  ]) async => (await _only)?.callMethod(
    interface,
    method,
    values,
    replySignature: DBusSignature(''),
  );

  Future<void> set(String property, DBusValue value) async =>
      (await _only)?.setProperty(player, property, value);

  /// What the players tell of themselves.
  Stream<DBusSignal> get signals =>
      DBusSignalStream(
        _client,
        path: DBusObjectPath('/org/mpris/MediaPlayer2'),
      ).map(
        (signal) => signal.name == 'PropertiesChanged'
            ? DBusPropertiesChangedSignal(signal)
            : signal,
      );

  Future<NowPlayingReading?> read() async {
    final properties = await this.properties();
    if (properties == null) return null;
    final app = (await this.properties(base))!;
    final metadata = properties['Metadata']!.asStringVariantDict();
    final isPlaying = properties['PlaybackStatus']!.asString() == 'Playing';
    bool can(String name) => properties['Can$name']!.asBoolean();
    return NowPlayingReading(
      title: metadata['xesam:title']!.asString(),
      performer: metadata['xesam:artist']?.asStringArray().single,
      isPlaying: isPlaying,
      duration: switch (metadata['mpris:length']) {
        null => null,
        final length => Duration(microseconds: length.asInt64()),
      },
      position: Duration(microseconds: properties['Position']!.asInt64()),
      rate: isPlaying ? properties['Rate']!.asDouble() : 0,
      controls: {
        if (can('Play') && can('Pause')) NowPlayingControl.playPause,
        if (can('GoPrevious')) NowPlayingControl.previous,
        if (can('GoNext')) NowPlayingControl.next,
        if (can('Seek')) ...{NowPlayingControl.seek, NowPlayingControl.skip},
        if (properties.containsKey('LoopStatus')) NowPlayingControl.repeat,
        if (properties.containsKey('Shuffle')) NowPlayingControl.shuffle,
        if (properties['MinimumRate'] != properties['MaximumRate'])
          NowPlayingControl.speed,
        if (app['CanRaise']!.asBoolean()) NowPlayingControl.open,
        if (app['CanQuit']!.asBoolean()) NowPlayingControl.stop,
      },
    );
  }

  /// Asks for [command] as a panel would, and does not mind a refusal.
  Future<void> press(NowPlayingCommand command) async {
    try {
      await switch (command) {
        NowPlayingCommand$Play() => call('Play'),
        NowPlayingCommand$Pause() => call('Pause'),
        NowPlayingCommand$Toggle() => call('PlayPause'),
        NowPlayingCommand$Stop() => call('Stop'),
        NowPlayingCommand$Previous() => call('Previous'),
        NowPlayingCommand$Next() => call('Next'),
        NowPlayingCommand$Skip(:final amount) => call('Seek', [
          DBusInt64(amount.inMicroseconds),
        ]),
        NowPlayingCommand$SeekTo(:final position) => seekTo(position),
        NowPlayingCommand$SetRepeat(:final repeat) => set(
          'LoopStatus',
          DBusString(switch (repeat) {
            PlaybackRepeat.off => 'None',
            PlaybackRepeat.one => 'Track',
            PlaybackRepeat.all => 'Playlist',
          }),
        ),
        NowPlayingCommand$SetShuffled(:final shuffled) => set(
          'Shuffle',
          DBusBoolean(shuffled),
        ),
        NowPlayingCommand$SetSpeed(:final speed) => set(
          'Rate',
          DBusDouble(speed),
        ),
        NowPlayingCommand$SetVolume(:final level) => set(
          'Volume',
          DBusDouble(level),
        ),
        NowPlayingCommand$Open() => call('Raise', const [], base),
      };
    } on DBusMethodResponseException {
      return;
    }
  }

  /// Goes to [position] of the track that is there, or of [track].
  Future<void> seekTo(Duration position, {DBusValue? track}) async {
    final metadata = (await properties())?['Metadata']?.asStringVariantDict();
    if (metadata == null) return;
    await call('SetPosition', [
      track ?? metadata['mpris:trackid']!,
      DBusInt64(position.inMicroseconds),
    ]);
  }
}

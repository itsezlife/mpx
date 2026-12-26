import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

/// The media panel of Windows as another process sees it: the media sessions
/// the system lists, and its commands to them.
final class WindowsPanel {
  WindowsPanel._(this._process, this._socket, this._answers);

  static Future<WindowsPanel> open() async {
    // The one that comes with Windows: the newer ones cannot reach its API.
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final process = await Process.start('powershell.exe', [
      '-NoProfile',
      '-NonInteractive',
      '-ExecutionPolicy',
      'Bypass',
      '-File',
      'test/now_playing/windows_panel.ps1',
      '${server.port}',
      Uri.file(Platform.resolvedExecutable).pathSegments.last,
    ]);
    // Read to the end, or it would wait for room.
    process.stdout.transform(utf8.decoder).listen(stdout.write);
    process.stderr.transform(utf8.decoder).listen(stderr.write);
    // Closed with the panel.
    // ignore: close_sinks
    final socket = await server.first.timeout(const Duration(seconds: 25));
    final panel = WindowsPanel._(
      process,
      socket,
      StreamIterator(
        socket
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter()),
      ),
    );
    await panel._next('its start');
    return panel;
  }

  final Process _process;
  final Socket _socket;
  final StreamIterator<String> _answers;

  Future<void> close() async {
    await _socket.close();
    _socket.destroy();
    _process.kill();
  }

  Future<Object?> _next(String what) async {
    final isThere = await _answers.moveNext().timeout(
      const Duration(seconds: 10),
      onTimeout: () => throw TimeoutException('no answer to $what'),
    );
    if (!isThere) throw StateError('no answer to $what');
    return switch (jsonDecode(_answers.current)) {
      {'error': final String error} => throw StateError('$what: $error'),
      {'answer': final answer} => answer,
      final other => throw FormatException('$what: $other'),
    };
  }

  Future<Object?> _ask(String line) {
    _socket.write('$line\n');
    return _next(line);
  }

  // The system passes on what it is told in its own time: asks until it says
  // the same for a while.
  Future<Object?> _settled(String line) async {
    var last = jsonEncode(await _ask(line));
    for (var same = 0; same < 4;) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final now = jsonEncode(await _ask(line));
      same = now == last ? same + 1 : 0;
      last = now;
    }
    return jsonDecode(last);
  }

  /// Every session the system has, by app.
  Future<Object?> sessions() => _ask('sessions');

  /// All the system says of the app's session, or null when it has none.
  Future<Map<String, Object?>?> properties() async =>
      await _settled('read') as Map<String, Object?>?;

  Future<NowPlayingReading?> read() async {
    final properties = await this.properties();
    if (properties == null) return null;
    final controls = properties['controls']! as Map<String, Object?>;
    final isPlaying = properties['status'] == 'Playing';
    Duration time(String name) =>
        Duration(microseconds: (properties[name]! as num).toInt() ~/ 10);
    return NowPlayingReading(
      title: properties['title']! as String,
      performer: properties['artist']! as String,
      isPlaying: isPlaying,
      duration: time('end'),
      position: time('position'),
      rate: isPlaying ? (properties['rate']! as num).toDouble() : 0,
      controls: {
        // The system offers the one of the two that does something.
        for (final (name, control) in const [
          ('Play', NowPlayingControl.playPause),
          ('Pause', NowPlayingControl.playPause),
          ('Stop', NowPlayingControl.stop),
          ('Previous', NowPlayingControl.previous),
          ('Next', NowPlayingControl.next),
          ('PlaybackPosition', NowPlayingControl.seek),
          ('Repeat', NowPlayingControl.repeat),
          ('Shuffle', NowPlayingControl.shuffle),
          ('PlaybackRate', NowPlayingControl.speed),
        ])
          if (controls['Is${name}Enabled'] == true) control,
      },
    );
  }

  /// Asks for [command] as a panel would. False when the system did not pass it
  /// on.
  Future<bool> press(NowPlayingCommand command) async {
    // The state before it has to be there.
    await properties();
    final answer = await _ask(switch (command) {
      NowPlayingCommand$Play() => 'press play',
      NowPlayingCommand$Pause() || NowPlayingCommand$Toggle() => 'press pause',
      NowPlayingCommand$Stop() => 'press stop',
      NowPlayingCommand$Previous() => 'press previous',
      NowPlayingCommand$Next() => 'press next',
      NowPlayingCommand$SeekTo(:final position) =>
        'press seek ${position.inMicroseconds * 10}',
      NowPlayingCommand$SetRepeat(:final repeat) =>
        'press repeat ${switch (repeat) {
          PlaybackRepeat.off => 'None',
          PlaybackRepeat.one => 'Track',
          PlaybackRepeat.all => 'List',
        }}',
      NowPlayingCommand$SetShuffled(:final shuffled) =>
        'press shuffle $shuffled',
      NowPlayingCommand$SetSpeed(:final speed) => 'press speed $speed',
      NowPlayingCommand$Open() => 'press open',
      // The system has no button for these.
      NowPlayingCommand$Skip() || NowPlayingCommand$SetVolume() => 'sessions',
    });
    // The surface hears it on its own way.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return answer == true;
  }

  /// What the app keeps awake, by the system's list of power requests.
  Future<Set<NowPlayingWake>> wakes() async {
    final held = (await _settled('wakes'))! as List<Object?>;
    return {
      if (held.contains('EXECUTION')) NowPlayingWake.app,
      if (held.contains('DISPLAY')) NowPlayingWake.screen,
    };
  }
}

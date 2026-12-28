import 'dart:io';
import 'dart:typed_data';

import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/src/now_playing/linux/linux_now_playing_surface_vm.dart';
import 'package:mpx_player/testing.dart';

import 'bus_player.dart';
import 'bus_sleep.dart';
import 'session_bus.dart';

/// The surface of Linux over a session bus, looked at and pressed by another
/// client of it.
void main() {
  test('there is one on Linux only', () {
    final surface = LinuxNowPlayingSurface.open(
      const LinuxNowPlayingApp(identity: 'An app'),
    );
    addTearDown(() => surface?.dispose());
    expect(surface != null, Platform.isLinux);
  });

  // The bus needs the sockets of a Unix.
  if (Platform.isWindows) return;

  late SessionBus bus;
  late BusPlayer panel;
  setUp(() async {
    bus = await SessionBus.start();
    panel = BusPlayer(bus.connect());
  });
  tearDown(() => bus.stop());

  LinuxNowPlayingSurface$VM create({
    LinuxNowPlayingApp app = const LinuxNowPlayingApp(
      identity: 'An app',
      name: 'app',
      canRaise: true,
    ),
    Duration Function()? clock,
    Map<String, String> environment = const {},
  }) {
    final surface = LinuxNowPlayingSurface$VM(
      app,
      connect: bus.connect,
      clock: clock,
      environment: environment,
    );
    addTearDown(surface.dispose);
    return surface;
  }

  group('contract', () {
    NowPlayingSurfaceContract.run(() async {
      final surface = create();
      final sleep = BusSleep(bus.connect());
      await sleep.openPortal();
      return NowPlayingSurfaceSubject(
        surface: surface,
        read: () async {
          await surface.settled;
          return panel.read();
        },
        press: (command) async {
          await surface.settled;
          await panel.press(command);
        },
        wakes: () async {
          await surface.settled;
          return sleep.wakes;
        },
      );
    });
  });

  NowPlayingState$Shown state({
    String song = 'one',
    NowPlayingDetails details = const NowPlayingDetails(title: 'A song'),
    NowPlayingStatus status = NowPlayingStatus.playing,
    Set<NowPlayingControl>? controls,
    Duration position = const Duration(seconds: 20),
    Duration? duration = const Duration(minutes: 3),
    double speed = 1,
    double? volume,
    Set<NowPlayingWake> wakes = const {},
  }) => NowPlayingState$Shown(
    item: PlaybackItem(
      key: PlaybackItemKey('here', song),
      kind: SoundKind.music,
      media: MediaKey.remote(song),
      mimeType: 'audio/mpeg',
    ),
    details: details,
    status: status,
    controls: controls ?? NowPlayingControl.values.toSet(),
    position: position,
    duration: duration,
    speed: speed,
    speeds: const [0.5, 1, 2],
    volume: volume,
    wakes: wakes,
  );

  test('the position is counted on, at the speed and to the end', () async {
    var now = Duration.zero;
    final surface = create(clock: () => now)..show(state(speed: 2));
    await surface.settled;
    now = const Duration(seconds: 10);
    expect((await panel.read())!.position, const Duration(seconds: 40));
    now = const Duration(minutes: 10);
    expect((await panel.read())!.position, const Duration(minutes: 3));
    surface.show(state(status: NowPlayingStatus.paused, speed: 2));
    now = const Duration(minutes: 11);
    expect((await panel.read())!.position, const Duration(seconds: 20));
  });

  test('a press on what was shown before is told to nobody', () async {
    final commands = <NowPlayingCommand>[];
    final surface = create()
      ..attach((command) {
        commands.add(command);
        return true;
      })
      ..show(state());
    await surface.settled;
    final before = (await panel.properties())!['Metadata']!
        .asStringVariantDict()['mpris:trackid'];
    await panel.seekTo(const Duration(seconds: 5), track: before);
    expect(commands, hasLength(1));

    surface.show(state(song: 'two'));
    await panel.seekTo(const Duration(seconds: 5), track: before);
    expect(commands, hasLength(1));
    // Out of the item, it is nowhere.
    await panel.seekTo(const Duration(minutes: 4));
    await panel.seekTo(-const Duration(seconds: 1));
    expect(commands, hasLength(1));
  });

  // What the players tell of themselves while [act] runs.
  Future<List<String>> toldDuring(
    LinuxNowPlayingSurface$VM surface,
    void Function() act,
  ) async {
    final told = <String>[];
    final listening = panel.signals.listen(
      (signal) => told.add(switch (signal) {
        DBusPropertiesChangedSignal() => [
          '${signal.propertiesInterface.split('.').last}:',
          ...signal.changedProperties.keys,
          for (final name in signal.invalidatedProperties) '-$name',
        ].join(' '),
        _ => '${signal.name}: ${signal.values.single.toNative()}',
      }),
    );
    await panel.names();
    act();
    await surface.settled;
    // Its answer comes behind what it told.
    await panel.read();
    await listening.cancel();
    return told;
  }

  test('tells what changed, once, and nothing else', () async {
    final surface = create()..show(state());
    await surface.settled;
    expect(
      await toldDuring(
        surface,
        () => surface
          ..show(state(status: NowPlayingStatus.loading))
          ..show(state(status: NowPlayingStatus.paused)),
      ),
      ['Player: PlaybackStatus'],
    );
    expect(
      await toldDuring(
        surface,
        () => surface.show(
          state(
            status: NowPlayingStatus.paused,
            controls: {NowPlayingControl.playPause, NowPlayingControl.seek},
          ),
        ),
      ),
      [
        'MediaPlayer2: CanQuit CanRaise',
        'Player: MinimumRate MaximumRate CanGoNext CanGoPrevious '
            '-LoopStatus -Shuffle',
      ],
    );
  });

  test('tells the position when it jumps, and only then', () async {
    var now = Duration.zero;
    final surface = create(clock: () => now)..show(state());
    await surface.settled;
    now = const Duration(seconds: 5);
    // Where it is by now anyway.
    expect(
      await toldDuring(
        surface,
        () => surface.show(state(position: const Duration(seconds: 25))),
      ),
      isEmpty,
    );
    expect(
      await toldDuring(
        surface,
        () => surface.show(state(position: const Duration(seconds: 90))),
      ),
      ['Seeked: 90000000'],
    );
    // Another item starts at its beginning, unless told otherwise.
    expect(
      await toldDuring(
        surface,
        () => surface.show(state(song: 'two', position: Duration.zero)),
      ),
      ['Player: Metadata'],
    );
    expect(
      await toldDuring(
        surface,
        () => surface.show(state(position: const Duration(seconds: 8))),
      ),
      ['Player: Metadata', 'Seeked: 8000000'],
    );
  });

  test('a picture is where the desktop finds it, while it is shown', () async {
    final runtime = Directory.systemTemp.createTempSync('runtime');
    addTearDown(() => runtime.deleteSync(recursive: true));
    final surface = create(environment: {'XDG_RUNTIME_DIR': runtime.path});
    Future<Uri?> showing(NowPlayingCover? cover) async {
      surface.show(
        state(
          details: NowPlayingDetails(title: 'A', cover: cover),
        ),
      );
      await surface.settled;
      final metadata = (await panel.properties())!['Metadata']!;
      final uri = metadata.asStringVariantDict()['mpris:artUrl'];
      return uri == null ? null : Uri.parse(uri.asString());
    }

    expect(await showing(null), isNull);
    expect(
      await showing(NowPlayingCover.uri(Uri.parse('https://a.b/c.png'))),
      Uri.parse('https://a.b/c.png'),
    );
    expect(
      await showing(const NowPlayingCover.file('/a song.png')),
      Uri.parse('file:///a%20song.png'),
    );

    final one = Uint8List.fromList([1, 2, 3]);
    final cover = NowPlayingCover.bytes(one, mimeType: 'image/png');
    final first = await showing(cover);
    expect(File.fromUri(first!).readAsBytesSync(), one);
    expect(await showing(cover), first);
    final two = Uint8List.fromList([4]);
    final second = await showing(
      NowPlayingCover.bytes(two, mimeType: 'image/png'),
    );
    // A panel that has the first keeps it under its address.
    expect(second, isNot(first));
    expect(File.fromUri(second!).readAsBytesSync(), two);
    expect(runtime.listSync(), hasLength(1));

    surface.dispose();
    await surface.settled;
    expect(runtime.listSync(), isEmpty);
  });

  test('a picture that cannot be kept leaves the rest shown', () async {
    final surface = create(environment: {'XDG_RUNTIME_DIR': '/not/there'})
      ..show(
        state(
          details: NowPlayingDetails(
            title: 'A song',
            cover: NowPlayingCover.bytes(Uint8List(1), mimeType: 'image/png'),
          ),
        ),
      );
    await surface.settled;
    expect((await panel.read())?.title, 'A song');
  });

  group('the name on the bus', () {
    for (final (what, app, environment, expected) in [
      (
        'is the one given',
        const LinuxNowPlayingApp(identity: 'An app', name: 'app'),
        const <String, String>{},
        'app',
      ),
      (
        'is its Flatpak, which may take no other',
        const LinuxNowPlayingApp(identity: 'An app', name: 'app'),
        const {'FLATPAK_ID': 'org.an.App'},
        'org.an.App',
      ),
      (
        'is its Snap',
        const LinuxNowPlayingApp(identity: 'An app'),
        const {'SNAP_INSTANCE_NAME': 'an-app'},
        'an-app',
      ),
      (
        'is its executable',
        const LinuxNowPlayingApp(identity: 'An app'),
        const <String, String>{},
        'flutter_tester',
      ),
      (
        'has what a name may have',
        const LinuxNowPlayingApp(identity: 'An app', name: '3 äpps.app'),
        const <String, String>{},
        '_3__pps.app',
      ),
    ]) {
      test(what, () async {
        final surface = create(app: app, environment: environment)
          ..show(state());
        await surface.settled;
        expect(await panel.names(), [expected]);
      });
    }

    test('is another for a second app that runs', () async {
      final one = create()..show(state());
      await one.settled;
      final two = create()..show(state());
      await two.settled;
      expect(await panel.names(), unorderedEquals(['app', 'app.instance$pid']));
      two.dispose();
      await two.settled;
      expect(await panel.names(), ['app']);
    });
  });

  test('without a bus nothing is shown and nothing fails', () async {
    final surface = LinuxNowPlayingSurface$VM(
      const LinuxNowPlayingApp(identity: 'An app'),
      connect: () => DBusClient(
        DBusAddress('unix:path=/not/there'),
        authClient: DBusAuthClient(uid: '1'),
      ),
      environment: const {},
    )..show(state(wakes: {NowPlayingWake.app, NowPlayingWake.screen}));
    await surface.settled;
    surface
      ..show(state(song: 'two'))
      ..dispose();
    await surface.settled;
  });

  test('says who the app is', () async {
    final surface = create(
      app: const LinuxNowPlayingApp(
        identity: 'An app',
        desktopEntry: 'org.an.App',
      ),
    )..show(state());
    await surface.settled;
    final app = (await panel.properties(BusPlayer.base))!;
    expect(app['Identity'], const DBusString('An app'));
    expect(app['DesktopEntry'], const DBusString('org.an.App'));
  });

  for (final (what, canRaise, environment, expected) in [
    ('is offered under X11', null, <String, String>{}, true),
    ('is not under Wayland', null, {'WAYLAND_DISPLAY': 'wayland-0'}, false),
    (
      'is where the app runs under X11 there',
      null,
      {'WAYLAND_DISPLAY': 'wayland-0', 'GDK_BACKEND': 'x11'},
      true,
    ),
    (
      'is where the app says it can',
      true,
      {'WAYLAND_DISPLAY': 'wayland-0'},
      true,
    ),
    ('is not where the app says it cannot', false, <String, String>{}, false),
  ]) {
    test('opening the app $what', () {
      final surface = create(
        app: LinuxNowPlayingApp(identity: 'An app', canRaise: canRaise),
        environment: environment,
      );
      expect(
        surface.controls,
        {...NowPlayingControl.values}
          ..removeWhere((it) => it == NowPlayingControl.open && !expected),
      );
    });
  }

  test('a command of the bus is told as what it means here', () async {
    final commands = <NowPlayingCommand>[];
    final surface = create()
      ..attach((command) {
        commands.add(command);
        return true;
      })
      ..show(state(volume: 1));
    await surface.settled;
    // Its player ends, and the app goes on.
    await panel.call('Quit', const [], BusPlayer.base);
    // A rate of nothing is a pause.
    await panel.set('Rate', const DBusDouble(0));
    // Below and over what there is.
    await panel.set('Volume', const DBusDouble(-1));
    await panel.set('Volume', const DBusDouble(1.5));
    await expectLater(
      panel.set('LoopStatus', const DBusString('Forever')),
      throwsA(isA<DBusInvalidArgsException>()),
    );
    expect(commands, const [
      NowPlayingCommand.stop(),
      NowPlayingCommand.pause(),
      NowPlayingCommand.setVolume(0),
      NowPlayingCommand.setVolume(1),
    ]);

    // Where a position can be chosen, an amount can be.
    commands.clear();
    surface.show(
      state(
        controls: {NowPlayingControl.playPause, NowPlayingControl.seek},
        status: NowPlayingStatus.paused,
      ),
    );
    await panel.press(const NowPlayingCommand.skip(Duration(seconds: 10)));
    await panel.press(const NowPlayingCommand.skip(Duration(seconds: -30)));
    await expectLater(
      panel.set('Volume', const DBusDouble(1)),
      throwsA(isA<DBusPropertyReadOnlyException>()),
    );
    expect(commands, const [
      NowPlayingCommand.seekTo(Duration(seconds: 30)),
      NowPlayingCommand.seekTo(Duration.zero),
    ]);
  });

  test('a screen is kept on by its saver where there is no portal', () async {
    final sleep = BusSleep(bus.connect());
    await sleep.openScreenSaver();
    final surface = create()
      ..show(state(wakes: {NowPlayingWake.app, NowPlayingWake.screen}));
    await surface.settled;
    expect(sleep.wakes, {NowPlayingWake.screen});
    expect(sleep.reasons, ['An app']);
    surface.show(state(song: 'two'));
    await surface.settled;
    expect(sleep.wakes, isEmpty);
  });

  test('tells who asks what it has', () async {
    final surface = create()..show(state());
    await surface.settled;
    final interfaces = {
      for (final interface in await panel.introspect())
        interface.name: interface,
    };
    for (final name in [BusPlayer.base, BusPlayer.player]) {
      expect(
        {
          for (final property in interfaces[name]!.properties)
            property.name: property.type,
        },
        {
          for (final MapEntry(:key, :value) in (await panel.properties(
            name,
          ))!.entries)
            key: value.signature,
        },
      );
    }
    expect(
      [for (final method in interfaces[BusPlayer.player]!.methods) method.name],
      [
        'Next',
        'Previous',
        'Pause',
        'PlayPause',
        'Stop',
        'Play',
        'Seek',
        'SetPosition',
        'OpenUri',
      ],
    );
  });

  test('the way to the bus does not hold the position back', () async {
    var now = Duration.zero;
    final surface = create(clock: () => now)..show(state());
    now = const Duration(seconds: 2);
    await surface.settled;
    expect((await panel.read())!.position, const Duration(seconds: 22));
  });

  // A client written by others, where there is a bus it can find.
  test('a player tool shows it and works it', () async {
    if (!SessionBus.isDaemon) {
      return markTestSkipped('only on a bus of its own daemon');
    }
    Future<String> ask(List<String> arguments) async {
      final result = await Process.run('playerctl', [
        '-p',
        'app',
        ...arguments,
      ]);
      expect(result.exitCode, 0, reason: '$arguments: ${result.stderr}');
      return (result.stdout as String).trim();
    }

    final commands = <NowPlayingCommand>[];
    final surface = create()
      ..attach((command) {
        commands.add(command);
        return true;
      })
      ..show(
        state(
          details: const NowPlayingDetails(
            title: 'A song',
            performer: 'A band',
            album: 'An album',
            cover: NowPlayingCover.file('/cover.png'),
          ),
          status: NowPlayingStatus.paused,
          volume: 0.5,
        ),
      );
    await surface.settled;
    expect(await ask(['status']), 'Paused');
    expect(
      await ask([
        'metadata',
        '--format',
        '{{title}}|{{artist}}|{{album}}|{{mpris:length}}|{{mpris:artUrl}}',
      ]),
      'A song|A band|An album|180000000|file:///cover.png',
    );
    expect(await ask(['position']), '20.000000');
    expect(await ask(['volume']), '0.500000');
    expect(await ask(['loop']), 'None');
    expect(await ask(['shuffle']), 'Off');
    for (final press in [
      ['play-pause'],
      ['next'],
      ['previous'],
      ['stop'],
      ['position', '40'],
      ['position', '10+'],
      ['loop', 'Track'],
      ['shuffle', 'On'],
      ['volume', '0.25'],
    ]) {
      await ask(press);
    }
    expect(commands, const [
      NowPlayingCommand.toggle(),
      NowPlayingCommand.next(),
      NowPlayingCommand.previous(),
      NowPlayingCommand.stop(),
      NowPlayingCommand.seekTo(Duration(seconds: 40)),
      NowPlayingCommand.skip(Duration(seconds: 10)),
      NowPlayingCommand.setRepeat(PlaybackRepeat.one),
      NowPlayingCommand.setShuffled(shuffled: true),
      NowPlayingCommand.setVolume(0.25),
    ]);
  });
}

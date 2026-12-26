import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';

/// What `AndroidNowPlayingSurface` says to its platform's side and takes from
/// it. The contract runs on a device (`example/integration_test`).
void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('dev.mpx.now_playing');
  const song = PlaybackItem(
    key: PlaybackItemKey('here', 'song'),
    kind: SoundKind.music,
    media: MediaKey.remote('song'),
    mimeType: 'audio/mpeg',
  );

  late List<MethodCall> told;
  late List<NowPlayingCommand> commands;
  late void Function() onCommand;

  Map<Object?, Object?> last() {
    expect(told, isNotEmpty, reason: 'the platform is told');
    return told.last.arguments as Map<Object?, Object?>;
  }

  Map<Object?, Object?> shown() => last()['shown']! as Map<Object?, Object?>;

  setUp(() {
    told = [];
    commands = [];
    onCommand = () {};
    messenger.setMockMethodCallHandler(channel, (call) async {
      told.add(call);
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  AndroidNowPlayingSurface open({
    AndroidNowPlayingLook look = const AndroidNowPlayingLook(),
  }) {
    final surface = AndroidNowPlayingSurface(look: look)
      ..attach((command) {
        commands.add(command);
        onCommand();
        return true;
      });
    addTearDown(surface.dispose);
    return surface;
  }

  NowPlayingState$Shown state({
    NowPlayingDetails details = const NowPlayingDetails(title: 'A song'),
    NowPlayingStatus status = NowPlayingStatus.playing,
    Set<NowPlayingControl> controls = const {NowPlayingControl.playPause},
    Set<NowPlayingWake> wakes = const {},
  }) => NowPlayingState$Shown(
    item: song,
    details: details,
    status: status,
    controls: controls,
    position: const Duration(seconds: 20),
    duration: const Duration(minutes: 3),
    speed: 1.5,
    speeds: const [1, 1.2, 1.5],
    skipBy: const Duration(seconds: 15),
    repeat: PlaybackRepeat.all,
    isShuffled: true,
    wakes: wakes,
  );

  /// The platform's side sends [name]; what it hears back.
  Future<void> press(Object? surface, String name, [Object? value]) {
    final answered = Completer<void>();
    unawaited(
      messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          MethodCall('command', {
            'surface': surface,
            'name': name,
            'value': ?value,
          }),
        ),
        (_) => answered.complete(),
      ),
    );
    return answered.future;
  }

  test('says how it looks as it is attached', () {
    open(
      look: const AndroidNowPlayingLook(
        channelId: 'sound',
        icon: 'ic_note',
        buttons: [NowPlayingControl.playPause, NowPlayingControl.stop],
        compactButtons: {NowPlayingControl.stop},
        words: AndroidNowPlayingWords(channel: 'Sound', stop: 'End'),
        staysFor: Duration(seconds: 5),
      ),
    );
    expect(told.single.method, 'open');
    expect(last(), containsPair('channelId', 'sound'));
    expect(last(), containsPair('icon', 'ic_note'));
    expect(last(), containsPair('buttons', ['playPause', 'stop']));
    expect(last(), containsPair('compactButtons', ['stop']));
    expect(last(), containsPair('staysFor', 5000000));
    expect(last()['words'], containsPair('channel', 'Sound'));
    expect(last()['words'], containsPair('stop', 'End'));
    expect(last()['words'], containsPair('next', 'Next'));
  });

  test('tells a state whole', () {
    open().show(
      state(
        details: const NowPlayingDetails(
          title: 'A song',
          performer: 'A band',
          album: 'An album',
        ),
        wakes: {NowPlayingWake.app},
      ),
    );
    expect(told.last.method, 'show');
    expect(last()['wakes'], ['app']);
    expect(shown(), {
      'id': 'here/song',
      'title': 'A song',
      'performer': 'A band',
      'album': 'An album',
      'isPlaying': true,
      'isLoading': false,
      'position': 20000000,
      'duration': 180000000,
      'speed': 1.5,
      'controls': ['playPause'],
      'skipBy': 15000000,
      'speeds': [1, 1.2, 1.5],
      'repeat': 'all',
      'isShuffled': true,
    });
  });

  test('tells that nothing is shown, and what stays awake', () {
    open().show(const NowPlayingState.hidden(wakes: {NowPlayingWake.app}));
    expect(last(), containsPair('shown', null));
    expect(last(), containsPair('wakes', ['app']));
  });

  test('sends a cover once, and that it went', () {
    final cover = NowPlayingCover.bytes(Uint8List(3), mimeType: 'image/png');
    final surface = open()
      ..show(
        state(
          details: NowPlayingDetails(title: '1', cover: cover),
        ),
      );
    expect(last()['cover'], {'bytes': Uint8List(3)});
    surface.show(
      state(
        details: NowPlayingDetails(title: '2', cover: cover),
      ),
    );
    expect(last(), isNot(contains('cover')));
    surface.show(state());
    expect(last(), containsPair('cover', null));
    surface.show(
      state(
        details: const NowPlayingDetails(
          title: '3',
          cover: NowPlayingCover.file('/a cover.png'),
        ),
      ),
    );
    expect(last()['cover'], {'path': '/a cover.png'});
    surface.show(
      state(
        details: NowPlayingDetails(
          title: '3',
          cover: NowPlayingCover.uri(Uri.parse('https://a.example/1')),
        ),
      ),
    );
    expect(last()['cover'], {'uri': 'https://a.example/1'});
  });

  for (final (name, value, command) in <(String, Object?, NowPlayingCommand)>[
    ('play', null, const NowPlayingCommand.play()),
    ('pause', null, const NowPlayingCommand.pause()),
    ('stop', null, const NowPlayingCommand.stop()),
    ('previous', null, const NowPlayingCommand.previous()),
    ('next', null, const NowPlayingCommand.next()),
    ('seekTo', 40000000, const NowPlayingCommand.seekTo(Duration(seconds: 40))),
    ('skip', -15000000, const NowPlayingCommand.skip(Duration(seconds: -15))),
    ('setRepeat', 'one', const NowPlayingCommand.setRepeat(PlaybackRepeat.one)),
    (
      'setShuffled',
      false,
      const NowPlayingCommand.setShuffled(shuffled: false),
    ),
    // The system has it in single precision.
    ('setSpeed', 1.2000000476837158, const NowPlayingCommand.setSpeed(1.2)),
    ('open', null, const NowPlayingCommand.open()),
  ]) {
    test('takes $name', () async {
      final surface = open();
      surface.show(state(controls: surface.controls));
      await press(last()['surface'], name, value);
      expect(commands, [command]);
    });
  }

  test('answers a command once what came of it is told', () async {
    final surface = open()..show(state());
    // A player settles, and its publisher tells, in microtasks of their own.
    Future<void> tell() async {
      for (var i = 0; i < 10; i++) {
        await null;
      }
      surface.show(state(status: NowPlayingStatus.paused));
    }

    onCommand = () => unawaited(tell());
    await press(last()['surface'], 'pause');
    expect(shown()['isPlaying'], isFalse);
  });

  test('takes nothing that is not on offer', () async {
    final surface = open()..show(state());
    await press(last()['surface'], 'next');
    surface.show(const NowPlayingState.hidden());
    await press(last()['surface'], 'pause');
    expect(commands, isEmpty);
  });

  test('takes nothing meant for the surface before it', () async {
    open().show(state());
    final before = last()['surface'];
    open().show(state());
    expect(last()['surface'], isNot(before));
    await press(before, 'pause');
    expect(commands, isEmpty);
  });

  test('says once that it is over, and nothing after it', () async {
    final surface = open()..show(state());
    final id = last()['surface'];
    surface
      ..dispose()
      ..dispose()
      ..show(state());
    expect(told.map((call) => call.method), ['open', 'show', 'close']);
    await press(id, 'pause');
    expect(commands, isEmpty);
  });

  test('is harmless in an app without its platform side', () async {
    messenger.setMockMethodCallHandler(channel, null);
    open().show(state());
    await pumpEventQueue();
  });
}

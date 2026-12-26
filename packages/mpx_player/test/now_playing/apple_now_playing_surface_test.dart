import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';

/// What the surface of iOS and macOS says to its native side. What the system
/// makes of it is held by the contract, in the example's integration tests.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('test.mpx.now_playing');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;
  late List<NowPlayingCommand> commands;

  bool hear(NowPlayingCommand command) {
    commands.add(command);
    return true;
  }

  setUp(() {
    calls = [];
    commands = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Map<Object?, Object?> argumentsOf(MethodCall call) => call.arguments as Map;

  // As the native side sends it, to the surface that called last.
  Future<void> press(String name, [Object? value]) =>
      messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          MethodCall('command', {
            'surface': argumentsOf(calls.last)['surface'],
            'name': name,
            'value': value,
          }),
        ),
        (_) {},
      );

  NowPlayingState$Shown state({
    String title = 'A song',
    NowPlayingCover? cover,
    Set<NowPlayingControl> controls = const {
      NowPlayingControl.playPause,
      NowPlayingControl.speed,
    },
  }) => NowPlayingState$Shown(
    item: const PlaybackItem(
      key: PlaybackItemKey('here', 'song'),
      kind: SoundKind.music,
      media: MediaKey.remote('song'),
      mimeType: 'audio/mpeg',
    ),
    details: NowPlayingDetails(title: title, cover: cover),
    status: NowPlayingStatus.playing,
    controls: controls,
    speeds: const [0.5, 1, 1.2, 1.7],
  );

  test('a state shown again is told again, for its position', () async {
    AppleNowPlayingSurface(channel: channel)
      ..attach(hear)
      ..show(state())
      ..show(state());
    await pumpEventQueue();
    expect([for (final call in calls) call.method], ['open', 'show', 'show']);
  });

  test('a cover goes over once', () async {
    final cover = NowPlayingCover.bytes(Uint8List(9), mimeType: 'image/png');
    AppleNowPlayingSurface(channel: channel)
      ..attach(hear)
      ..show(state(cover: cover))
      ..show(state(cover: cover, title: 'Another'))
      ..show(const NowPlayingState.hidden())
      ..show(state(cover: cover));
    await pumpEventQueue();
    expect(
      [
        for (final call in calls.skip(1))
          argumentsOf(call).containsKey('cover')
              ? argumentsOf(call)['cover']
              : 'kept',
      ],
      [
        isA<Map<Object?, Object?>>(),
        'kept',
        isNull,
        isA<Map<Object?, Object?>>(),
      ],
    );
  });

  test('a speed comes back as the one offered', () async {
    AppleNowPlayingSurface(channel: channel)
      ..attach(hear)
      ..show(state());
    await pumpEventQueue();
    // The system has it in single precision.
    await press('setSpeed', 1.2000000476837158);
    expect(commands, [const NowPlayingCommand.setSpeed(1.2)]);
  });

  test('a command on its way while its button went is not told', () async {
    final surface = AppleNowPlayingSurface(channel: channel)
      ..attach(hear)
      ..show(state());
    await pumpEventQueue();
    surface.show(state(controls: {NowPlayingControl.playPause}));
    await press('setSpeed', 1.0);
    expect(commands, isEmpty);
    surface.show(const NowPlayingState.hidden());
    await press('pause');
    expect(commands, isEmpty);
  });

  test('one that is replaced says and hears nothing more', () async {
    final first = AppleNowPlayingSurface(channel: channel)
      ..attach((_) => fail('told to the one before'))
      ..show(state());
    await pumpEventQueue();
    AppleNowPlayingSurface(channel: channel)
      ..attach(hear)
      ..show(state());
    await pumpEventQueue();
    first.dispose();
    calls.removeWhere((call) => call.method == 'close');
    await press('pause');
    expect(commands, [const NowPlayingCommand.pause()]);
  });

  test('is there on iOS and macOS alone', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    expect(
      [
        for (final platform in TargetPlatform.values)
          if ((debugDefaultTargetPlatformOverride = platform) == platform &&
              AppleNowPlayingSurface.open() != null)
            platform,
      ],
      [TargetPlatform.iOS, TargetPlatform.macOS],
    );
  });

  test('an app without the native side has none, and no error', () async {
    messenger.setMockMethodCallHandler(channel, null);
    AppleNowPlayingSurface(channel: channel)
      ..attach(hear)
      ..show(state())
      ..dispose();
    await pumpEventQueue();
  });
}

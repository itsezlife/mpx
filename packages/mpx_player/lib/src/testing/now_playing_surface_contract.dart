import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/now_playing/now_playing_command.dart';
import 'package:mpx_player/src/now_playing/now_playing_details.dart';
import 'package:mpx_player/src/now_playing/now_playing_state.dart';
import 'package:mpx_player/src/now_playing/now_playing_surface.dart';
import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/playback_queue.dart';

/// What a system's media controls show, read from the system's side.
///
/// A part the system does not have, or lets nobody read, is null and is not
/// checked.
final class NowPlayingReading {
  /// Creates a reading.
  const NowPlayingReading({
    required this.title,
    required this.isPlaying,
    this.controls,
    this.performer,
    this.duration,
    this.position,
    this.rate,
  });

  /// The first line.
  final String title;

  /// Whether the item sounds.
  final bool isPlaying;

  /// What is offered.
  final Set<NowPlayingControl>? controls;

  /// The second line.
  final String? performer;

  /// The length.
  final Duration? duration;

  /// Where the item is.
  final Duration? position;

  /// How fast [position] moves.
  final double? rate;
}

/// What [NowPlayingSurfaceContract] tests, and how to look at it from the
/// system's side.
final class NowPlayingSurfaceSubject {
  /// Creates a subject.
  const NowPlayingSurfaceSubject({
    required this.surface,
    required this.read,
    required this.press,
    this.wakes,
  });

  /// The surface, to which nothing is attached.
  final NowPlayingSurface surface;

  /// What the system shows once it has settled, or null for nothing.
  final FutureOr<NowPlayingReading?> Function() read;

  /// Has the system ask for a command the way its user does. One the system has
  /// no button for right now is not asked for.
  final FutureOr<void> Function(NowPlayingCommand command) press;

  /// What is kept awake once the system has settled; null where that cannot be
  /// read, and is not checked.
  final FutureOr<Set<NowPlayingWake>> Function()? wakes;
}

/// What every [NowPlayingSurface] does.
abstract final class NowPlayingSurfaceContract {
  static const PlaybackItem _song = PlaybackItem(
    key: PlaybackItemKey('here', 'song'),
    kind: SoundKind.music,
    media: MediaKey.remote('song'),
    mimeType: 'audio/mpeg',
  );

  /// A command of each control but play and pause.
  static const Map<NowPlayingControl, NowPlayingCommand> _commands = {
    NowPlayingControl.stop: NowPlayingCommand.stop(),
    NowPlayingControl.previous: NowPlayingCommand.previous(),
    NowPlayingControl.next: NowPlayingCommand.next(),
    NowPlayingControl.seek: NowPlayingCommand.seekTo(Duration(seconds: 40)),
    NowPlayingControl.skip: NowPlayingCommand.skip(Duration(seconds: -15)),
    NowPlayingControl.repeat: NowPlayingCommand.setRepeat(PlaybackRepeat.one),
    NowPlayingControl.shuffle: NowPlayingCommand.setShuffled(shuffled: true),
    NowPlayingControl.speed: NowPlayingCommand.setSpeed(1.5),
    NowPlayingControl.volume: NowPlayingCommand.setVolume(0.25),
    NowPlayingControl.open: NowPlayingCommand.open(),
  };

  /// Declares the tests over the surfaces [create] makes.
  static void run(FutureOr<NowPlayingSurfaceSubject> Function() create) {
    late NowPlayingSurfaceSubject subject;
    late NowPlayingSurface surface;
    late List<NowPlayingCommand> commands;

    setUp(() async {
      subject = await create();
      commands = [];
      surface = subject.surface
        ..attach((command) {
          commands.add(command);
          return true;
        });
    });
    tearDown(() => surface.dispose());

    NowPlayingState$Shown state({
      String title = 'A song',
      NowPlayingStatus status = NowPlayingStatus.playing,
      Set<NowPlayingControl>? controls,
      double speed = 1,
      Duration position = const Duration(seconds: 20),
      Set<NowPlayingWake> wakes = const {},
    }) => NowPlayingState$Shown(
      item: _song,
      details: NowPlayingDetails(title: title, performer: 'A band'),
      status: status,
      controls: controls ?? surface.controls,
      position: position,
      duration: const Duration(minutes: 3),
      speed: speed,
      speeds: const [1, 1.5, 2],
      skipBy: const Duration(seconds: 15),
      volume: surface.controls.contains(NowPlayingControl.volume) ? 0.5 : null,
      wakes: wakes,
    );

    Future<NowPlayingReading> read() async {
      final reading = await subject.read();
      expect(reading, isNotNull, reason: 'something is shown');
      return reading!;
    }

    test('shows nothing at first', () async {
      expect(await subject.read(), isNull);
    });

    test('shows what it is told', () async {
      surface.show(state(speed: 1.5));
      final reading = await read();
      expect(reading.title, 'A song');
      expect(reading.isPlaying, isTrue);
      expect(reading.performer, anyOf(isNull, 'A band'));
      expect(reading.duration, anyOf(isNull, const Duration(minutes: 3)));
      expect(reading.rate, anyOf(isNull, 1.5));
    });

    test('brings back pause and play', () async {
      const toggle = NowPlayingCommand.toggle();
      if (!surface.controls.contains(NowPlayingControl.playPause)) return;
      surface.show(state());
      await subject.press(const NowPlayingCommand.pause());
      expect(commands, [anyOf(const NowPlayingCommand.pause(), toggle)]);
      commands.clear();
      surface.show(state(status: NowPlayingStatus.paused));
      await subject.press(const NowPlayingCommand.play());
      expect(commands, [anyOf(const NowPlayingCommand.play(), toggle)]);
    });

    for (final MapEntry(key: control, value: command) in _commands.entries) {
      test('brings back ${control.name} as it came', () async {
        if (!surface.controls.contains(control)) return;
        surface.show(state());
        await subject.press(command);
        expect(commands, [command]);
      });
    }

    test('offers nothing but the controls of its state', () async {
      surface.show(state(controls: {NowPlayingControl.playPause}));
      expect(
        (await read()).controls,
        anyOf(isNull, {NowPlayingControl.playPause}),
      );
      for (final command in _commands.values) {
        await subject.press(command);
      }
      expect(commands, isEmpty);
    });

    test('shows the last of several states', () async {
      surface
        ..show(state(title: 'One'))
        ..show(state(title: 'Two'))
        ..show(state(title: 'Two', status: NowPlayingStatus.paused));
      var reading = await read();
      expect(reading.title, 'Two');
      expect(reading.isPlaying, isFalse);
      expect(reading.rate, anyOf(isNull, 0));
      surface.show(state(title: 'Two', status: NowPlayingStatus.loading));
      reading = await read();
      expect(reading.isPlaying, isFalse);
    });

    test('shows nothing once hidden, and shows again', () async {
      surface
        ..show(state())
        ..show(const NowPlayingState.hidden());
      expect(await subject.read(), isNull);
      surface.show(state(title: 'Another'));
      expect((await read()).title, 'Another');
    });

    test('is over once disposed', () async {
      surface
        ..show(state())
        ..dispose();
      expect(await subject.read(), isNull);
      await subject.press(const NowPlayingCommand.pause());
      expect(commands, isEmpty);
      surface
        ..show(state())
        ..dispose();
      expect(await subject.read(), isNull);
    });

    test('goes to a new position', () async {
      surface
        ..show(state(status: NowPlayingStatus.paused))
        ..show(
          state(
            status: NowPlayingStatus.paused,
            position: const Duration(seconds: 90),
          ),
        );
      expect(
        (await read()).position,
        anyOf(isNull, const Duration(seconds: 90)),
      );
    });

    test('keeps awake what its state names, shown or not', () async {
      final wakes = subject.wakes;
      if (wakes == null) return;
      expect(await wakes(), isEmpty);
      surface.show(state(wakes: {NowPlayingWake.app, NowPlayingWake.screen}));
      expect(await wakes(), {NowPlayingWake.app, NowPlayingWake.screen});
      surface.show(const NowPlayingState.hidden(wakes: {NowPlayingWake.app}));
      expect(await wakes(), {NowPlayingWake.app});
      surface.dispose();
      expect(await wakes(), isEmpty);
    });
  }
}

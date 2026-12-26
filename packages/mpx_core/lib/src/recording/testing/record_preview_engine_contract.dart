import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/recording/record_preview_engine.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';

/// What a [RecordPreviewEngine] contract run needs.
final class RecordPreviewEngineHarness {
  /// Creates a harness around [engine].
  const RecordPreviewEngineHarness({
    required this.engine,
    required this.take,
    required this.broken,
    required this.pass,
    this.settle = pumpEventQueue,
    this.tolerance = Duration.zero,
  });

  /// The engine under test.
  final RecordPreviewEngine engine;

  /// A take it can play, of two seconds at least.
  final RecordedTake take;

  /// A take whose file cannot be played.
  final RecordedTake broken;

  /// Lets this much time pass for what plays.
  final FutureOr<void> Function(Duration time) pass;

  /// Lets the engine's work run, as the opening of a file.
  final Future<void> Function() settle;

  /// How far a position may be from the one asked for.
  final Duration tolerance;
}

/// The contract every [RecordPreviewEngine] meets; see its documentation.
abstract final class RecordPreviewEngineContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<RecordPreviewEngineHarness> Function() create) {
    group('RecordPreviewEngine contract', () {
      late RecordPreviewEngineHarness harness;
      setUp(() async => harness = await create());

      RecordPreviewTrack open([RecordedTake? take]) {
        final track = harness.engine.open(take ?? harness.take);
        addTearDown(track.close);
        return track;
      }

      void expectAt(RecordPreviewTrack track, Duration position) => expect(
        track.state.value.position.inMicroseconds,
        closeTo(position.inMicroseconds, harness.tolerance.inMicroseconds),
      );

      const part = Duration(milliseconds: 500);

      test('is there at once and silent, at the start', () async {
        final track = open();
        expect(track.state.value.position, Duration.zero);
        await harness.settle();
        await harness.pass(part);
        expect(track.state.value.position, Duration.zero);
        expect(track.state.value.stand, RecordPreviewStand.open);
      });

      test('plays, also when asked before the file is open, and tells its '
          'position', () async {
        final track = open();
        final told = <Duration>{};
        track.state.addListener(() => told.add(track.state.value.position));
        track.play();
        await harness.settle();
        await harness.pass(part);
        expectAt(track, part);
        expect(told, isNotEmpty);

        track.pause();
        await harness.settle();
        final at = track.state.value.position;
        await harness.pass(part);
        expect(track.state.value.position, at);
        track.play();
        await harness.settle();
        await harness.pass(part);
        expectAt(track, at + part);
      });

      test('is where it is sought at once, before the file is open and '
          'after', () async {
        final track = open()..seek(part);
        expect(track.state.value.position, part);
        await harness.settle();
        expectAt(track, part);
        track.seek(part * 2);
        expect(track.state.value.position, part * 2);
        track.play();
        await harness.settle();
        await harness.pass(part);
        expectAt(track, part * 3);
      });

      test('ends, and plays again from where it is sought', () async {
        final track = open()
          ..seek(harness.take.duration - part)
          ..play();
        await harness.settle();
        await harness.pass(part * 2);
        await harness.settle();
        expect(track.state.value.stand, RecordPreviewStand.ended);
        track
          ..seek(part)
          ..play();
        await harness.settle();
        await harness.pass(part);
        expect(track.state.value.stand, RecordPreviewStand.open);
        expectAt(track, part * 2);
      });

      test('takes a volume and a way to it', () async {
        final track = open()
          ..setVolume(.2)
          ..play()
          ..setVolume(1, fade: part);
        await harness.settle();
        await harness.pass(part);
        expectAt(track, part);
      });

      test('says that a file cannot be played, and throws nothing', () async {
        final track = open(harness.broken)..play();
        await harness.settle();
        expect(track.state.value.stand, RecordPreviewStand.failed);
      });

      test('has the picture of a round, and none of a voice', () async {
        final track = open();
        await harness.settle();
        expect(
          track.state.value.picture,
          harness.take.kind == RecordKind.round ? isNotNull : isNull,
        );
      });

      test('is silent once closed, and closes twice', () async {
        final track = open()..play();
        await harness.settle();
        var told = 0;
        track.state.addListener(() => told++);
        await track.close();
        await track.close();
        track
          ..play()
          ..seek(part)
          ..setVolume(1)
          ..pause();
        await harness.pass(part);
        expect(told, 0);
      });
    });
  }
}

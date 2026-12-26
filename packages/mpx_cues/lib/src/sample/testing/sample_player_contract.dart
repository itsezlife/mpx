import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_cues/src/sample/sample_player.dart';
import 'package:mpx_cues/src/sample/sample_source.dart';

/// What a [SamplePlayer] contract run needs besides the player.
final class SamplePlayerHarness {
  /// Creates a harness around [player].
  const SamplePlayerHarness({
    required this.player,
    required this.asset,
    required this.file,
    required this.broken,
    this.finish,
    this.dispose,
  });

  /// The player under test, with nothing loaded.
  final SamplePlayer player;

  /// An asset that can be loaded, well under a second long.
  final SampleSource asset;

  /// A file that can be loaded, well under a second long.
  final SampleSource file;

  /// A source that cannot be loaded.
  final SampleSource broken;

  /// Lets what sounds come to its end. Null where it does by itself.
  final FutureOr<void> Function()? finish;

  /// Releases what the harness made.
  final FutureOr<void> Function()? dispose;
}

/// The contract every [SamplePlayer] meets; see its documentation. It plays at
/// volume 0: no test makes a sound.
abstract final class SamplePlayerContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<SamplePlayerHarness> Function() create) {
    group('SamplePlayer contract', () {
      late SamplePlayerHarness harness;
      late SamplePlayer player;

      setUp(() async {
        harness = await create();
        player = harness.player;
      });
      tearDown(() async => harness.dispose?.call());

      test('plays an asset and a file to their end', () async {
        for (final source in [harness.asset, harness.file]) {
          await player.load(source);
          expect(player.isLoaded(source), isTrue);
          final playback = player.play(source, volume: 0);
          await harness.finish?.call();
          expect(await playback.ended, SampleEnd.finished);
        }
      });

      test('plays for every use', () async {
        await player.load(harness.asset);
        for (final use in SampleUse.values) {
          final playback = player.play(harness.asset, volume: 0, use: use);
          await harness.finish?.call();
          expect(await playback.ended, SampleEnd.finished, reason: use.name);
        }
      });

      test(
        'a sample not loaded yet is silent, and loaded by its play',
        () async {
          final first = player.play(harness.asset, volume: 0);
          expect(await first.ended, SampleEnd.silent);
          await player.load(harness.asset);
          final second = player.play(harness.asset, volume: 0);
          await harness.finish?.call();
          expect(await second.ended, SampleEnd.finished);
        },
      );

      test('a source that cannot be read is silent and nothing more', () async {
        await player.load(harness.broken);
        expect(player.isLoaded(harness.broken), isFalse);
        final playback = player.play(harness.broken, volume: 0);
        expect(await playback.ended, SampleEnd.silent);
        player.unload(harness.broken);
      });

      test('a stopped sound ends, once', () async {
        await player.load(harness.asset);
        final playback = player.play(harness.asset, volume: 0)
          ..stop()
          ..stop();
        expect(await playback.ended, SampleEnd.stopped);
        playback.stop();
      });

      test('two plays of one sample both end', () async {
        await player.load(harness.asset);
        final first = player.play(harness.asset, volume: 0);
        final second = player.play(harness.asset, volume: 0);
        await harness.finish?.call();
        expect(await first.ended, isNot(SampleEnd.silent));
        expect(await second.ended, SampleEnd.finished);
      });

      test(
        'an unloaded sample ends and is silent until loaded again',
        () async {
          await player.load(harness.asset);
          final playback = player.play(harness.asset, volume: 0);
          player.unload(harness.asset);
          expect(await playback.ended, SampleEnd.stopped);
          expect(player.isLoaded(harness.asset), isFalse);
          await player.load(harness.asset);
          await player.load(harness.asset);
          expect(player.isLoaded(harness.asset), isTrue);
        },
      );
    });
  }
}

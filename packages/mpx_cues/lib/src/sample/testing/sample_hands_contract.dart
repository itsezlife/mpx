import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_cues/src/sample/sample_hands.dart';
import 'package:mpx_cues/src/sample/sample_source.dart';

/// What a [SampleHands] contract run needs besides the hands.
final class SampleHandsHarness {
  /// Creates a harness around [hands].
  const SampleHandsHarness({
    required this.hands,
    required this.asset,
    required this.file,
    required this.broken,
    this.finish,
    this.dispose,
  });

  /// The hands under test, with nothing open.
  final SampleHands hands;

  /// An asset that can be opened, well under a second long.
  final SampleSource asset;

  /// A file that can be opened, well under a second long.
  final SampleSource file;

  /// A source that cannot be opened.
  final SampleSource broken;

  /// Lets what sounds come to its end. Null where it does by itself.
  final FutureOr<void> Function()? finish;

  /// Releases what the harness made besides [hands].
  final FutureOr<void> Function()? dispose;
}

/// The contract every [SampleHands] meets; see its documentation. It plays at
/// volume 0: no test makes a sound.
abstract final class SampleHandsContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<SampleHandsHarness> Function() create) {
    group('SampleHands contract', () {
      late SampleHandsHarness harness;
      late SampleHands hands;

      setUp(() async {
        harness = await create();
        hands = harness.hands;
      });
      tearDown(() async {
        await hands.dispose();
        await harness.dispose?.call();
      });

      test('opens an asset and a file and plays them to the end', () async {
        for (final source in [harness.asset, harness.file]) {
          expect(await hands.load(source), isTrue);
          final voice = hands.play(source, volume: 0);
          await harness.finish?.call();
          expect(await voice.ended, isTrue);
        }
      });

      test('says when a source cannot be opened', () async {
        expect(await hands.load(harness.broken), isFalse);
      });

      test('what is not open makes no sound', () async {
        expect(await hands.play(harness.asset, volume: 0).ended, isFalse);
      });

      test('opens anew what was open, as after a lost sound service', () async {
        expect(await hands.load(harness.asset), isTrue);
        expect(await hands.load(harness.asset), isTrue);
        final voice = hands.play(harness.asset, volume: 0);
        await harness.finish?.call();
        expect(await voice.ended, isTrue);
      });

      test('carries out calls in order', () async {
        final first = hands.load(harness.asset);
        hands.unload(harness.asset);
        final second = hands.load(harness.asset);
        await first;
        expect(await second, isTrue);
        final voice = hands.play(harness.asset, volume: 0);
        await harness.finish?.call();
        expect(await voice.ended, isTrue);
      });

      test('a voice ends when it is stopped, unloaded or disposed', () async {
        await hands.load(harness.asset);
        final stopped = hands.play(harness.asset, volume: 0)
          ..stop()
          ..stop();
        await stopped.ended;
        final unloaded = hands.play(harness.asset, volume: 0);
        hands.unload(harness.asset);
        await unloaded.ended;
        await hands.load(harness.asset);
        final disposed = hands.play(harness.asset, volume: 0);
        await hands.dispose();
        await disposed.ended;
        await hands.dispose();
        expect(await hands.load(harness.asset), isFalse);
      });
    });
  }
}

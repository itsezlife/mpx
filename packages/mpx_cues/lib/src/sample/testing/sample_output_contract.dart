import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_cues/src/sample/decoded/sample_output.dart';

/// What a [SampleOutput] contract run needs besides the output.
final class SampleOutputHarness<S extends Object> {
  /// Creates a harness around [output].
  const SampleOutputHarness({
    required this.output,
    required this.sound,
    required this.broken,
    this.finish,
    this.dispose,
  });

  /// The output under test, which may sound.
  final SampleOutput<S> output;

  /// A sound file it reads, well under a second long.
  final Uint8List sound;

  /// A file it cannot read.
  final Uint8List broken;

  /// Lets what sounds come to its end. Null where it does by itself.
  final FutureOr<void> Function()? finish;

  /// Releases what the harness made besides [output].
  final FutureOr<void> Function()? dispose;
}

/// The contract every [SampleOutput] meets; see its documentation. It plays at
/// volume 0: no test makes a sound.
abstract final class SampleOutputContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run<S extends Object>(
    FutureOr<SampleOutputHarness<S>> Function() create,
  ) {
    group('SampleOutput contract', () {
      late SampleOutputHarness<S> harness;
      late SampleOutput<S> output;

      setUp(() async {
        harness = await create();
        output = harness.output;
      });
      tearDown(() async {
        await output.dispose();
        await harness.dispose?.call();
      });

      Future<S> decoded() async {
        final sample = await output.decode(harness.sound);
        expect(sample, isNotNull);
        return sample!;
      }

      test('plays what it read, as often as asked, to the end', () async {
        final sample = await decoded();
        final voices = [
          output.play(sample, volume: 0),
          output.play(sample, volume: 0),
        ];
        await harness.finish?.call();
        for (final voice in voices) {
          expect(await voice.ended, isTrue);
        }
      });

      test('answers null for what it cannot read, and reads on', () async {
        expect(await output.decode(harness.broken), isNull);
        await decoded();
      });

      test('a voice ends when it is stopped, once', () async {
        final voice = output.play(await decoded(), volume: 0)
          ..stop()
          ..stop();
        await voice.ended;
      });

      test('a voice goes on without its sample', () async {
        final sample = await decoded();
        final voice = output.play(sample, volume: 0);
        output.release(sample);
        await harness.finish?.call();
        expect(await voice.ended, isTrue);
      });

      test('disposed, every voice is over and nothing sounds', () async {
        final sample = await decoded();
        final voice = output.play(sample, volume: 0);
        await output.dispose();
        await output.dispose();
        await voice.ended;
        expect(await output.play(sample, volume: 0).ended, isFalse);
      });
    });
  }
}

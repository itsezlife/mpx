import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/recording/record_speech.dart';
import 'package:mpx_core/src/recording/spoken_text.dart';

/// What a [RecordRecogniser] contract run needs.
final class RecordRecogniserHarness {
  /// Creates a harness around [recogniser].
  const RecordRecogniserHarness({
    required this.recogniser,
    required this.speech,
    this.afterSpeech,
    this.settle = pumpEventQueue,
  });

  /// The recogniser under test.
  final RecordRecogniser recogniser;

  /// A sound in which something is said.
  final List<Float32List> speech;

  /// Runs once the recogniser was given [speech]; a fake says its text here.
  final void Function()? afterSpeech;

  /// Lets the recogniser work.
  final Future<void> Function() settle;
}

/// The contract every [RecordRecogniser] meets; see its documentation.
abstract final class RecordRecogniserContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<RecordRecogniserHarness> Function() create) {
    group('RecordRecogniser contract', () {
      late RecordRecogniserHarness harness;
      setUp(() async => harness = await create());

      test('gives the text of a sound, and is done with it', () async {
        final sound = StreamController<Float32List>();
        final texts = <SpokenText>[];
        final done = harness.recogniser
            .recognise('owner', sound.stream)
            .forEach(texts.add);
        harness.speech.forEach(sound.add);
        await harness.settle();
        harness.afterSpeech?.call();
        await sound.close();
        await done;
        expect(texts.last.isEmpty, isFalse);
        var before = Duration.zero;
        for (final word in texts.last.words) {
          expect(word.start, greaterThanOrEqualTo(before));
          expect(word.end, greaterThanOrEqualTo(word.start));
          before = word.start;
        }
      });

      test('is silent once let go, and lets the sound go', () async {
        var lets = false;
        final sound = StreamController<Float32List>(
          onCancel: () => lets = true,
        );
        var texts = 0;
        final listening = harness.recogniser
            .recognise('owner', sound.stream)
            .listen((_) => texts++);
        harness.speech.forEach(sound.add);
        await listening.cancel();
        final before = texts;
        harness.afterSpeech?.call();
        await harness.settle();
        expect(texts, before);
        expect(lets, isTrue);
        await sound.close();
      });
    });
  }
}

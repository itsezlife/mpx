import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/speech/clip_file.dart';
import 'package:mpx_core/src/speech/clip_recogniser.dart';
import 'package:mpx_core/src/speech/speech_failure.dart';
import 'package:mpx_core/src/speech/spoken_language.dart';

/// What a [ClipRecogniser] contract run needs.
final class ClipRecogniserHarness {
  /// Creates a harness around [recogniser].
  const ClipRecogniserHarness({
    required this.recogniser,
    required this.spoken,
    required this.silent,
    this.mimeType = 'audio/ogg',
    this.language = const SpokenLanguage('en'),
    this.unheardMimeType,
    this.settle = pumpEventQueue,
    this.dispose,
  });

  /// The recogniser under test.
  final ClipRecogniser recogniser;

  /// A file of [mimeType] in which something is said in [language].
  final Uint8List spoken;

  /// A file of [mimeType] in which nothing is said.
  final Uint8List silent;

  /// What the files are.
  final String mimeType;

  /// What is spoken in [spoken].
  final SpokenLanguage language;

  /// What a file is whose sound the recogniser cannot have; null when it takes
  /// every file.
  final String? unheardMimeType;

  /// Lets the recogniser work for a while.
  final Future<void> Function() settle;

  /// Releases what the harness made.
  final FutureOr<void> Function()? dispose;
}

/// The contract every [ClipRecogniser] meets; see its documentation. It holds
/// for one that decodes the file and for one that sends it away.
abstract final class ClipRecogniserContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<ClipRecogniserHarness> Function() create) {
    group('ClipRecogniser contract', () {
      late ClipRecogniserHarness harness;
      late ClipRecogniser recogniser;
      late List<ClipFile> opened;

      setUp(() async {
        harness = await create();
        recogniser = harness.recogniser;
        opened = [];
      });
      tearDown(() => harness.dispose?.call());

      SpokenClip clip(Uint8List bytes, {String? mimeType}) => SpokenClip(
        key: Object(),
        mimeType: mimeType ?? harness.mimeType,
        open: () async {
          final file = ClipFile.bytes(bytes);
          opened.add(file);
          return file;
        },
      );

      /// Hears [clip] to its end: one last event, and the file given back
      /// before it.
      Future<ClipHearing> hear(
        SpokenClip clip, {
        SpokenLanguage? language,
      }) async {
        final events = <ClipHearing>[];
        await recogniser.hear(clip, language: language).forEach((event) {
          events.add(event);
          if (event is ClipHearing$Heard || event is ClipHearing$Failed) {
            expect(opened.every((file) => file.isReleased), isTrue);
          }
        });
        expect(
          events.where(
            (event) =>
                event is ClipHearing$Heard || event is ClipHearing$Failed,
          ),
          [events.last],
        );
        return events.last;
      }

      test('does nothing before it is listened to', () async {
        recogniser.hear(clip(harness.spoken));
        await harness.settle();
        expect(opened, isEmpty);
      });

      test('hears what is said, in which language and by whom', () async {
        final subject = clip(harness.spoken);
        expect(recogniser.refusalOf(subject), isNull);
        final last = await hear(subject);
        final speech = (last as ClipHearing$Heard).speech;
        expect(opened, hasLength(1));
        expect(speech.text.isEmpty, isFalse);
        expect(speech.text.isProvisional, isFalse);
        expect(speech.writer.name, isNotEmpty);
        expect(speech.language?.isSameBase(harness.language) ?? true, isTrue);
      });

      test('hears it in the language it is told', () async {
        final last = await hear(
          clip(harness.spoken),
          language: harness.language,
        );
        expect(
          (last as ClipHearing$Heard).speech.language ?? harness.language,
          harness.language,
        );
      });

      test('says when nothing is said', () async {
        expect(
          await hear(clip(harness.silent)),
          const ClipHearing.failed(SpeechFailure.noSpeech()),
        );
      });

      test('says when the file is not reached', () async {
        final gone = SpokenClip(
          key: 'gone',
          mimeType: harness.mimeType,
          open: () async => throw StateError('gone'),
        );
        expect(
          await hear(gone),
          const ClipHearing.failed(SpeechFailure.unreachable()),
        );
      });

      test('knows a file it cannot hear without opening it', () async {
        final mimeType = harness.unheardMimeType;
        if (mimeType == null) return markTestSkipped('takes every file');
        final subject = clip(harness.spoken, mimeType: mimeType);
        final reason = recogniser.refusalOf(subject);
        expect(reason, isNotNull);
        expect(await hear(subject), ClipHearing.failed(reason!));
        expect(opened, isEmpty);
      });

      test('let go, it is silent and gives the file back', () async {
        final events = <ClipHearing>[];
        final listening = recogniser
            .hear(clip(harness.spoken))
            .listen(events.add);
        await null;
        await listening.cancel();
        final count = events.length;
        await harness.settle();
        expect(events, hasLength(count));
        expect(opened.every((file) => file.isReleased), isTrue);
      });
    });
  }
}

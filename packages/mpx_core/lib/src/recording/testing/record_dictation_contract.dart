import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/recording/record_phase.dart';
import 'package:mpx_core/src/recording/record_session.dart';
import 'package:mpx_core/src/recording/record_speech.dart';
import 'package:mpx_core/src/recording/record_speech_policy.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';
import 'package:mpx_core/src/recording/testing/fake_record_recogniser.dart';
import 'package:mpx_core/src/recording/testing/fake_record_text_sink.dart';
import 'package:mpx_core/src/recording/testing/record_session_contract.dart';
import 'package:mpx_core/src/speech/live_speech.dart';
import 'package:mpx_core/src/speech/spoken_language.dart';
import 'package:mpx_core/src/speech/spoken_text.dart';

/// The host's side of a [RecordDictationContract] run: hand it to the session
/// under test, with its [policy].
final class RecordDictationHost extends RecordSessionHost {
  /// The recogniser the session must use, if it uses one.
  final FakeRecordRecogniser recogniser = FakeRecordRecogniser();

  /// The sink the session must use.
  final FakeRecordTextSink sink = FakeRecordTextSink();

  /// A policy that has every use of speech.
  static final RecordSpeechPolicy policy = RecordSpeechPolicy.android.copyWith(
    slides: true,
  );

  /// What the host says of speech.
  RecordSpeechAccess access = RecordSpeechAccess.besideVoice;

  /// The user's setting for the live transcript.
  bool wantsTranscript = true;

  /// The languages the host says are spoken.
  List<SpokenLanguage> languages = const [];

  /// The host's part the session must use.
  late final RecordSpeech speech = RecordSpeech(
    recogniser: recogniser,
    sink: sink,
    accessFor: (_) => access,
    wantsTranscript: () => wantsTranscript,
    languagesFor: (_) => languages,
  );
}

/// The contract of dictation and of the live transcript for every
/// [RecordSession] that has them; see its documentation.
abstract final class RecordDictationContract {
  /// Runs it as a test group. [create] builds a fresh session over the host
  /// it is given, for each test. [hear] lets it hear a text, the whole of it
  /// since the dictation or the recording began or went on from a take.
  /// [holdWords] keeps the last words of what ends from now on away, until
  /// [endWords] gives them, as for [hear].
  static void run(
    FutureOr<RecordSessionHarness> Function(RecordDictationHost host) create, {
    required void Function(RecordSession session, SpokenText text) hear,
    required void Function(RecordSession session) holdWords,
    required void Function(RecordSession session, SpokenText text) endWords,
  }) {
    group('RecordSession contract, dictation', () {
      const owner = 'owner';
      const some = Duration(seconds: 3);
      late RecordDictationHost host;
      late RecordSessionHarness harness;
      late RecordSession session;
      late List<RecordPhase> phases;
      late List<RecordCue> cues;

      setUp(() async {
        host = RecordDictationHost();
        harness = await create(host);
        session = harness.session;
        phases = [];
        cues = [];
        session.phase.addListener(() => phases.add(session.phase.value));
        session.cues.listen(cues.add);
      });
      tearDown(() async {
        await session.dispose();
        await harness.dispose?.call();
      });

      Future<void> settle() => harness.settle();
      void say(String text) => hear(session, wordsOf(text));

      /// Dictates held, with 'one two' said.
      Future<void> dictate() async {
        host.access = RecordSpeechAccess.insteadOfVoice;
        expect(session.dictate(owner), isTrue);
        await settle();
        say('one two');
        await settle();
      }

      /// Records a voice, locked, with 'one two three' said.
      Future<void> record() async {
        session
          ..start(owner)
          ..lock();
        await settle();
        await harness.record(some);
        say('one two three');
        await settle();
      }

      LiveDictation? dictation() => switch (session.phase.value) {
        RecordPhase$DictatingHeld(:final dictation) ||
        RecordPhase$DictatingLocked(:final dictation) ||
        RecordPhase$DictationPaused(:final dictation) => dictation,
        RecordPhase() => null,
      };

      RecordedTake take() => (session.phase.value as RecordPhase$Preview).take;

      /// Whether the preview offers no cut, which skips the test.
      bool cannotTrim() {
        final preview = session.phase.value as RecordPhase$Preview;
        if (preview.trimRules != null) return false;
        markTestSkipped('cannot be cut');
        return true;
      }

      test('offers what the host and the user say', () {
        expect(session.dictationFor(owner), RecordDictationOffer.none);
        host.wantsTranscript = false;
        expect(session.dictationFor(owner), RecordDictationOffer.slide);
        host.access = RecordSpeechAccess.insteadOfVoice;
        expect(session.dictationFor(owner), RecordDictationOffer.hold);
        host.access = RecordSpeechAccess.none;
        expect(session.dictationFor(owner), RecordDictationOffer.none);
        expect(session.dictate(owner), isFalse);
        expect(session.phase.value, const RecordPhase.idle());
      });

      test('dictates held, and keeps the text when it ends', () async {
        await dictate();
        expect(phases.first, isA<RecordPhase$Starting>());
        expect(session.phase.value, isA<RecordPhase$DictatingHeld>());
        expect(dictation()!.text.text, 'one two');
        expect(session.start(owner), isFalse);
        expect(session.dictate(owner), isFalse);
        session.keepText();
        expect(session.phase.value, isA<RecordPhase$Finishing>());
        await settle();
        expect(session.phase.value, const RecordPhase.idle());
        expect(host.sink.kept, [(owner, 'one two')]);
        expect(host.sink.sent, isEmpty);
        expect(host.sender.sent, isEmpty);
        expect(host.store.takes, isEmpty);
        expect(cues, [RecordCue.started, RecordCue.stopped]);
      });

      test('a later text replaces the one before', () async {
        await dictate();
        say('one too many');
        await settle();
        expect(dictation()!.text.text, 'one too many');
      });

      test('locked, it pauses, goes on and sends its text once', () async {
        await dictate();
        session
          ..lock()
          ..pause();
        expect(session.phase.value, isA<RecordPhase$DictationPaused>());
        await settle();
        session.resume();
        await settle();
        expect(session.phase.value, isA<RecordPhase$DictatingLocked>());
        say('one two three');
        await settle();
        session
          ..sendText()
          ..sendText();
        await settle();
        expect(host.sink.sent, [(owner, 'one two three')]);
        expect(host.sink.kept, isEmpty);
        expect(session.phase.value, const RecordPhase.idle());
        expect(cues, [
          RecordCue.started,
          RecordCue.locked,
          RecordCue.paused,
          RecordCue.resumed,
          RecordCue.sent,
        ]);
      });

      test('locked while it starts, it starts locked', () async {
        host.access = RecordSpeechAccess.insteadOfVoice;
        session
          ..dictate(owner)
          ..lock();
        await settle();
        expect(session.phase.value, isA<RecordPhase$DictatingLocked>());
      });

      for (final (name, end) in [
        ('send', (RecordSession session) => session.send()),
        ('stop', (RecordSession session) => session.stopToPreview()),
        ('keep the text', (RecordSession session) => session.keepText()),
        ('send the text', (RecordSession session) => session.sendText()),
        ('cancel', (RecordSession session) => session.cancel()),
      ]) {
        test('$name while it starts drops it', () async {
          host.access = RecordSpeechAccess.insteadOfVoice;
          session.dictate(owner);
          end(session);
          expect(session.phase.value, const RecordPhase.idle());
          await settle();
          expect(session.phase.value, const RecordPhase.idle());
          expect(host.sink.kept, isEmpty);
          expect(host.sink.sent, isEmpty);
        });
      }

      test('cancelled, its text is gone', () async {
        await dictate();
        session.cancel();
        await settle();
        expect(session.phase.value, const RecordPhase.idle());
        expect(host.sink.kept, isEmpty);
        expect(cues.last, RecordCue.cancelled);
      });

      test('with nothing said it gives nothing', () async {
        host.access = RecordSpeechAccess.insteadOfVoice;
        session.dictate(owner);
        await settle();
        session.keepText();
        await settle();
        expect(session.phase.value, const RecordPhase.idle());
        expect(host.sink.kept, isEmpty);
      });

      test('a text the host does not take stays', () async {
        host.sink.takesEverything = false;
        await dictate();
        session
          ..lock()
          ..sendText();
        await settle();
        expect(session.phase.value, isA<RecordPhase$DictationPaused>());
        expect(dictation()!.text.text, 'one two');
      });

      test('a refused start is told, and idle again', () async {
        harness.refuseNext();
        host.access = RecordSpeechAccess.insteadOfVoice;
        session.dictate(owner);
        await settle();
        expect(phases, contains(isA<RecordPhase$Refused>()));
        expect(session.phase.value, const RecordPhase.idle());
      });

      test('an owner that leaves keeps the text', () async {
        await dictate();
        expect(session.leave(owner), RecordLeave.mayLeave);
        expect(session.phase.value, const RecordPhase.idle());
        await settle();
        expect(host.sink.kept, [(owner, 'one two')]);
      });

      test('a voice intent does nothing to it', () async {
        await dictate();
        final before = session.phase.value;
        session
          ..send()
          ..stopToPreview()
          ..setViewOnce(viewOnce: true)
          ..trim(null)
          ..resume()
          ..switchKind(owner, RecordKind.round);
        expect(session.phase.value, before);
      });

      test('a held voice turns into a dictation, locked', () async {
        host.wantsTranscript = false;
        session.start(owner);
        await settle();
        await harness.record(some);
        expect(session.dictate(owner), isTrue);
        expect(session.phase.value, isA<RecordPhase$DictatingLocked>());
        await settle();
        say('one');
        await settle();
        session.keepText();
        await settle();
        expect(host.sink.kept, [(owner, 'one')]);
        expect(host.sender.sent, isEmpty);
        expect(host.store.takes, isEmpty);
        expect(cues, isNot(contains(RecordCue.cancelled)));
      });

      test('a voice that stands by itself does not', () async {
        host.wantsTranscript = false;
        session
          ..start(owner)
          ..lock();
        await settle();
        await harness.record(some);
        expect(session.dictate(owner), isFalse);
        session.stopToPreview();
        await settle();
        expect(session.dictate(owner), isFalse);
        expect(session.phase.value, isA<RecordPhase$Preview>());
      });

      test('a round does not', () async {
        host.wantsTranscript = false;
        session.switchKind(owner, RecordKind.round);
        expect(session.dictate(owner), isFalse);
        expect(session.phase.value.kind, RecordKind.round);
      });

      test('a voice is written down from the lock on', () async {
        session.start(owner);
        await settle();
        await harness.record(some);
        expect(
          (session.phase.value as RecordPhase$RecordingHeld)
              .recording
              .transcript,
          isNull,
        );
        session.lock();
        await settle();
        say('one');
        await settle();
        expect(
          (session.phase.value as RecordPhase$RecordingLocked)
              .recording
              .transcript
              ?.text,
          'one',
        );
        session.stopToPreview();
        await settle();
        expect(take().transcript?.text, 'one');
      });

      test('a trim keeps its words, and going on adds to them', () async {
        await record();
        session.stopToPreview();
        await settle();
        if (cannotTrim()) return;
        session.trim(const RecordTrim(Duration.zero, Duration(seconds: 2)));
        expect(take().keptTranscript!.text, 'one two');
        session.trim(null);
        expect(take().keptTranscript!.text, 'one two three');
        session
          ..trim(const RecordTrim(Duration.zero, Duration(seconds: 2)))
          ..resume();
        await settle();
        await harness.record(const Duration(seconds: 1));
        say('four');
        await settle();
        session.stopToPreview();
        await settle();
        expect(take().transcript!.text, 'one two four');
        expect(take().transcript!.words.last.start, const Duration(seconds: 2));
      });

      test('a sent voice carries no text', () async {
        await record();
        session.send();
        await settle();
        expect(host.sender.sent.single.$2.transcript, isNull);
      });

      test('the text of a preview goes in place of the voice', () async {
        await record();
        session
          ..sendText()
          ..stopToPreview();
        await settle();
        if (cannotTrim()) return;
        session
          ..trim(const RecordTrim(Duration(seconds: 1), Duration(seconds: 3)))
          ..sendText();
        await settle();
        expect(host.sink.sent, [(owner, 'two three')]);
        expect(host.sender.sent, isEmpty);
        expect(host.store.takes, isEmpty);
        expect(session.phase.value, const RecordPhase.idle());
      });

      test('a preview whose text is not taken stays', () async {
        host.sink.takesEverything = false;
        await record();
        session.stopToPreview();
        await settle();
        final before = session.phase.value;
        session.sendText();
        await settle();
        expect(session.phase.value, before);
      });

      test('the text of a preview goes to the field', () async {
        await record();
        session.stopToPreview();
        await settle();
        session.keepText();
        await settle();
        expect(host.sink.kept, [(owner, 'one two three')]);
        expect(host.store.takes, isEmpty);
        expect(session.phase.value, const RecordPhase.idle());
        expect(cues.last, RecordCue.stopped);
      });

      LiveSpeech? awaited() => switch (session.phase.value) {
        RecordPhase$Finishing(:final speech) => speech,
        RecordPhase() => null,
      };

      void endWith(String text) => endWords(session, wordsOf(text));

      test('the end of a dictation waits for its last words', () async {
        holdWords(session);
        await dictate();
        session.keepText();
        await settle();
        expect(awaited()!.text.text, 'one two');
        session
          ..keepText()
          ..sendText()
          ..resume();
        expect(awaited(), isNotNull);
        endWith('one two three');
        await settle();
        expect(host.sink.kept, [(owner, 'one two three')]);
        expect(session.phase.value, const RecordPhase.idle());
      });

      test('the wait is skipped, with the text there is', () async {
        holdWords(session);
        await dictate();
        session.sendText();
        await settle();
        session.skipLastWords();
        await settle();
        expect(host.sink.sent, [(owner, 'one two')]);
        session.skipLastWords();
        expect(session.phase.value, const RecordPhase.idle());
      });

      test('cancelled in the wait, a dictation is gone', () async {
        holdWords(session);
        await dictate();
        session.keepText();
        await settle();
        session.cancel();
        expect(session.phase.value, const RecordPhase.idle());
        await settle();
        expect(host.sink.kept, isEmpty);
        expect(cues.last, RecordCue.cancelled);
      });

      test('an owner that leaves in the wait frees the session', () async {
        holdWords(session);
        await dictate();
        session.sendText();
        await settle();
        expect(session.leave(owner), RecordLeave.mayLeave);
        expect(session.phase.value, const RecordPhase.idle());
        await settle();
        expect(host.sink.sent, isEmpty);
        endWith('one two three');
        await settle();
        expect(host.sink.sent, [(owner, 'one two three')]);
        expect(session.phase.value, const RecordPhase.idle());
      });

      test('disposed in the wait, the text there is stays', () async {
        holdWords(session);
        await dictate();
        session.keepText();
        await settle();
        await session.dispose();
        expect(host.sink.kept, [(owner, 'one two')]);
      });

      test('the last words of a take come in its preview', () async {
        holdWords(session);
        await record();
        session.stopToPreview();
        await settle();
        RecordPhase$Preview preview() =>
            session.phase.value as RecordPhase$Preview;
        expect(preview().awaitsWords, isTrue);
        session.sendText();
        await settle();
        expect(awaited()!.text.text, 'one two three');
        session.cancel();
        await settle();
        expect(preview().take.transcript!.text, 'one two three');
        expect(host.sink.sent, isEmpty);
        session.sendText();
        endWith('one two three four');
        await settle();
        expect(host.sink.sent, [(owner, 'one two three four')]);
        expect(session.phase.value, const RecordPhase.idle());
      });

      test('a take in which nothing was said stays', () async {
        holdWords(session);
        session
          ..start(owner)
          ..lock();
        await settle();
        await harness.record(some);
        session.stopToPreview();
        await settle();
        session.sendText();
        await settle();
        expect(awaited(), isNotNull);
        session.skipLastWords();
        await settle();
        expect(session.phase.value, isA<RecordPhase$Preview>());
        expect(host.sink.sent, isEmpty);
      });

      test('a language is picked while it is written down', () async {
        const language = SpokenLanguage('de');
        await dictate();
        session.pickLanguage(language);
        await settle();
        expect(dictation()!.speech.language, language);
        expect(dictation()!.speech.isLanguagePicked, isTrue);
        session.pickLanguage(null);
        await settle();
        expect(dictation()!.speech.isLanguagePicked, isFalse);
      });

      test('a voice without a text sends none, and gets none later', () async {
        host.wantsTranscript = false;
        session
          ..start(owner)
          ..lock();
        await settle();
        await harness.record(some);
        session.stopToPreview();
        await settle();
        final before = session.phase.value;
        session.sendText();
        await settle();
        expect(session.phase.value, before);
        host.wantsTranscript = true;
        session.resume();
        await settle();
        expect(
          (session.phase.value as RecordPhase$RecordingLocked)
              .recording
              .transcript,
          isNull,
        );
      });
    });
  }

  /// [text] with a second for each word, for a session to hear.
  static SpokenText wordsOf(String text) => SpokenText([
    for (final (i, word) in text.split(' ').indexed)
      SpokenWord(
        i == 0 ? word : ' $word',
        start: Duration(seconds: i),
        end: Duration(seconds: i + 1),
      ),
  ]);
}

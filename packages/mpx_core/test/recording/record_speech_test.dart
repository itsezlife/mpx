import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

void main() {
  RecordSpeech speech(RecordSpeechAccess access, {bool wants = true}) =>
      RecordSpeech(
        recogniser: FakeRecordRecogniser(),
        sink: FakeRecordTextSink(),
        accessFor: (_) => access,
        wantsTranscript: () => wants,
      );

  group('V-56, what is offered', () {
    for (final platform in SoundPlatform.values) {
      final policy = RecordSpeechPolicy.of(platform);
      final isOn = platform == SoundPlatform.android;

      (RecordDictationOffer, bool) of(RecordSpeech speech) => (
        speech.offerFor('owner', policy),
        speech.transcribesFor('owner', policy),
      );

      test('S-91 ${platform.name}: nothing where the host says no', () {
        expect(of(speech(RecordSpeechAccess.none)), (
          RecordDictationOffer.none,
          false,
        ));
      });

      test('S-92 (R-69) ${platform.name}: the transcript, and no slide', () {
        expect(of(speech(RecordSpeechAccess.besideVoice)), (
          RecordDictationOffer.none,
          isOn,
        ));
      });

      test('S-93 (R-67) ${platform.name}: the slide without it', () {
        expect(of(speech(RecordSpeechAccess.besideVoice, wants: false)), (
          isOn ? RecordDictationOffer.slide : RecordDictationOffer.none,
          false,
        ));
      });

      test('S-94 (R-68) ${platform.name}: holding for a voice', () {
        expect(of(speech(RecordSpeechAccess.insteadOfVoice)), (
          isOn ? RecordDictationOffer.hold : RecordDictationOffer.none,
          false,
        ));
      });
    }

    test('S-90 (O-04) without the entry nothing is reachable', () async {
      final session = FakeRecordSession();
      addTearDown(session.dispose);
      expect(session.dictationFor('owner'), RecordDictationOffer.none);
      expect(session.dictate('owner'), isFalse);
      session
        ..start('owner')
        ..lock();
      await pumpEventQueue();
      session.record(const Duration(seconds: 1));
      expect(session.dictate('owner'), isFalse);
      session
        ..keepText()
        ..sendText();
      expect(
        (session.phase.value as RecordPhase$RecordingLocked)
            .recording
            .transcript,
        isNull,
      );
      session
        ..stopToPreview()
        ..sendText();
      expect(session.phase.value, isA<RecordPhase$Preview>());
    });

    test('a host switches one on', () {
      final policy = RecordSpeechPolicy.off.copyWith(slides: true);
      expect(
        speech(RecordSpeechAccess.besideVoice).offerFor('owner', policy),
        RecordDictationOffer.slide,
      );
      expect(policy, isNot(RecordSpeechPolicy.off));
      expect(policy.copyWith(slides: false), RecordSpeechPolicy.off);
    });
  });

  group('SpokenText', () {
    const second = Duration(seconds: 1);
    final text = RecordDictationContract.wordsOf('one two three');

    test('writes its words one after the other', () {
      expect(text.text, 'one two three');
      expect(text.isEmpty, isFalse);
      expect(const SpokenText().isEmpty, isTrue);
      expect(text, RecordDictationContract.wordsOf('one two three'));
      expect(text.hashCode, isNot(const SpokenText().hashCode));
    });

    test('keeps the words of a range, timed from its start', () {
      final kept = text.within(
        const RecordTrim(Duration(milliseconds: 1400), Duration(seconds: 3)),
      );
      expect(kept.text, 'two three');
      expect(kept.words.first.start, Duration.zero);
      expect(kept.words.last.start, const Duration(milliseconds: 600));
      expect(text.within(null), text);
    });

    test('goes on with another, with one space between', () {
      final on = text.followedBy(
        RecordDictationContract.wordsOf('four'),
        at: second * 5,
      );
      expect(on.text, 'one two three four');
      expect(on.words.last.start, second * 5);
      const spaced = SpokenText([
        SpokenWord(' four', start: Duration.zero, end: second),
      ]);
      expect(text.followedBy(spaced, at: second).text, 'one two three four');
      expect(text.followedBy(const SpokenText(), at: second), text);
      expect(const SpokenText().followedBy(text, at: Duration.zero), text);
    });
  });

  test('a take carries its text through its changes', () {
    const take = RecordedTake(
      path: '/take',
      kind: RecordKind.voice,
      duration: Duration(seconds: 3),
    );
    final text = RecordDictationContract.wordsOf('one two three');
    final written = take.withTranscript(text);
    expect(written, isNot(take));
    const trim = RecordTrim(Duration.zero, Duration(seconds: 1));
    final changed = written.withTrim(trim).withViewOnce(viewOnce: true);
    expect(changed.transcript, text);
    expect(changed.keptTranscript?.text, 'one');
    expect(written.withTranscript(null), take);
  });
}

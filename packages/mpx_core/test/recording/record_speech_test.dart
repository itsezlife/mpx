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
          true,
        ));
      });

      test('S-93 (R-67) ${platform.name}: no slide without it', () {
        expect(of(speech(RecordSpeechAccess.besideVoice, wants: false)), (
          RecordDictationOffer.none,
          false,
        ));
      });

      test('S-94 (R-68) ${platform.name}: holding for a voice', () {
        expect(of(speech(RecordSpeechAccess.insteadOfVoice)), (
          RecordDictationOffer.hold,
          false,
        ));
      });

      test('V-56 ${platform.name}: how a text ends', () {
        expect(
          (
            policy.locksDictation,
            policy.keepsText,
            policy.silenceEnds?.inSeconds,
            policy.longestWritten?.inMinutes,
            policy.keptBeforeLock.inMinutes,
          ),
          switch (platform) {
            SoundPlatform.android => (false, true, null, 10, 10),
            SoundPlatform.ios => (true, true, null, null, 10),
            SoundPlatform.desktop => (false, false, null, 10, 10),
            SoundPlatform.web => (false, true, 30, null, 10),
          },
        );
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

    test('without times a trim takes nothing away', () {
      final untimed = SpokenText.untimed('one two');
      expect(untimed.isTimed, isFalse);
      expect(
        untimed.within(const RecordTrim(second, Duration(seconds: 2))),
        untimed,
      );
      expect(untimed.followedBy(text, at: second).isTimed, isFalse);
      expect(text.isTimed, isTrue);
    });

    test('says which words may still change', () {
      const said = SpokenText([
        SpokenWord(' one', start: Duration.zero, end: second),
        SpokenWord(' tw', start: second, end: second, isProvisional: true),
      ]);
      expect(said.isProvisional, isTrue);
      expect(said.within(null).words.last.isProvisional, isTrue);
      expect(said.committed.isProvisional, isFalse);
      expect(said.committed.text, 'one tw');
      expect(said.toString(), isNot(contains('one')));
    });

    test('says where its words are written', () {
      const said = SpokenText([
        SpokenWord(' One', start: Duration.zero, end: second),
        SpokenWord(', two', start: second, end: second),
        SpokenWord(' three ', start: second, end: second),
      ]);
      expect(
        [
          for (final (:start, :end) in said.ranges)
            said.text.substring(start, end),
        ],
        ['One', ', two', 'three'],
      );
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

// This package depends on the core alone, so it stands for any package that
// draws a record control without a recorder.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

/// A record control of the plainest kind: it reads the phase, nothing else.
class _RecordControl extends StatelessWidget {
  const _RecordControl(this.session);

  final RecordSession session;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: session.phase,
    builder: (context, phase, _) => switch (phase) {
      RecordPhase$Idle(:final kind) => _text('idle ${kind.name}'),
      RecordPhase$Starting() => _text('starting'),
      RecordPhase$RecordingHeld(:final recording) => _live('held', recording),
      RecordPhase$RecordingLocked(:final recording) => _live(
        'locked',
        recording,
      ),
      RecordPhase$Paused(:final recording) => _live('paused', recording),
      RecordPhase$Preview(:final take) => _text(
        'preview ${take.keptDuration.inSeconds}',
      ),
      RecordPhase$DictatingHeld(:final dictation) ||
      RecordPhase$DictatingLocked(:final dictation) ||
      RecordPhase$DictationPaused(
        :final dictation,
      ) => _text('dictating ${dictation.text.text}'),
      RecordPhase$Finishing() => _text('finishing'),
      RecordPhase$Refused(:final reason) => _text('refused $reason'),
    },
  );

  static Widget _text(String text) =>
      Text(text, textDirection: TextDirection.ltr);

  static Widget _live(String name, LiveRecording recording) => Column(
    children: [
      _text('$name ${recording.elapsed.inSeconds}'),
      if (recording.picture case final picture?)
        SizedBox.square(dimension: 100, child: _picture(picture)),
    ],
  );

  static Widget _picture(RecordPicture picture) => ClipOval(
    child: FittedBox(
      fit: BoxFit.cover,
      child: Transform.flip(
        flipX: picture.isMirrored,
        child: RotatedBox(
          quarterTurns: picture.quarterTurns,
          child: SizedBox(
            width: picture.size.width.toDouble(),
            height: picture.size.height.toDouble(),
            child: Texture(textureId: picture.textureId),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('a control draws every phase and hears every cue', (
    tester,
  ) async {
    final session = FakeRecordSession(
      minimum: const Duration(milliseconds: 500),
    );
    addTearDown(session.dispose);
    final phases = <Type>{session.phase.value.runtimeType};
    session.phase.addListener(
      () => phases.add(session.phase.value.runtimeType),
    );
    final cues = <RecordCue>{};
    session.cues.listen(cues.add);
    const owner = 'owner';
    const second = Duration(seconds: 1);

    await tester.pumpWidget(_RecordControl(session));
    Future<void> shows(String text) async {
      await tester.pump();
      expect(find.text(text), findsOneWidget);
    }

    await shows('idle voice');
    session.switchKind(owner, RecordKind.round);
    await shows('idle round');

    session
      ..holdsStart = true
      ..start(owner);
    await shows('starting');
    session
      ..open()
      ..holdsStart = false;
    await tester.pump();
    session
      ..record(second)
      ..show(
        const RecordPicture(
          textureId: 7,
          size: MediaDimensions(640, 480),
          quarterTurns: 1,
          isMirrored: true,
        ),
      );
    await shows('held 1');
    expect(tester.widget<Texture>(find.byType(Texture)).textureId, 7);

    session.lock();
    await shows('locked 1');
    session.pause();
    await shows('paused 1');
    session.resume();
    await shows('locked 1');
    session.record(second);
    await shows('locked 2');
    session.stopToPreview();
    await shows('preview 2');
    session.trim(const RecordTrim(Duration.zero, second));
    await shows('preview 1');
    session.send();
    expect(session.phase.value, isA<RecordPhase$Finishing>());
    await shows('idle round');

    // The other ways a recording ends.
    session.start(owner, raised: true);
    await tester.pump();
    session.cancel();
    session.start(owner);
    await tester.pump();
    session.send();
    session.start(owner);
    await tester.pump();
    session
      ..record(second)
      ..stopToPreview()
      ..cancel()
      ..refuseNext = const RecordRefusal.sound(SoundRefusal.callInProgress)
      ..start(owner);
    await shows('idle round');

    expect(phases, {
      RecordPhase$Idle,
      RecordPhase$Starting,
      RecordPhase$RecordingHeld,
      RecordPhase$RecordingLocked,
      RecordPhase$Paused,
      RecordPhase$Preview,
      RecordPhase$Finishing,
      RecordPhase$Refused,
    });
    expect(cues, RecordCue.values.toSet());
  });
}

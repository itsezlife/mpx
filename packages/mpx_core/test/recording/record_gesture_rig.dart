import 'package:mpx_core/src/recording/record_gesture_event.dart';
import 'package:mpx_core/src/recording/record_gesture_policy.dart';
import 'package:mpx_core/src/recording/record_intent.dart';
import 'package:mpx_core/src/recording/record_phase.dart';
import 'package:mpx_core/src/recording/record_speech.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';

/// Drives a [RecordGesturePolicy] as a control would, without a session: a
/// test says where the session is.
final class RecordGestureRig {
  RecordGestureRig(
    this.policy, {
    this.input = RecordInputClass.touch,
    this.width = RecordWidthClass.narrow,
  });

  static const LiveRecording recording = LiveRecording(
    ownerKey: 'owner',
    kind: RecordKind.voice,
  );
  static const RecordPhase idle = RecordPhase.idle();
  static const RecordPhase starting = RecordPhase.starting(
    ownerKey: 'owner',
    kind: RecordKind.voice,
  );
  static const RecordPhase held = RecordPhase.recordingHeld(recording);
  static const RecordPhase locked = RecordPhase.recordingLocked(recording);
  static const RecordPhase paused = RecordPhase.paused(recording);
  static const RecordPhase preview = RecordPhase.preview(
    ownerKey: 'owner',
    take: RecordedTake(
      path: '/take',
      kind: RecordKind.voice,
      duration: Duration(seconds: 3),
    ),
  );
  static const LiveDictation dictation = LiveDictation(ownerKey: 'owner');
  static const RecordPhase dictating = RecordPhase.dictatingHeld(dictation);
  static const RecordPhase dictatingLocked = RecordPhase.dictatingLocked(
    dictation,
  );
  static const RecordPhase dictationPaused = RecordPhase.dictationPaused(
    dictation,
  );
  static const RecordPhase finishing = RecordPhase.finishing(
    ownerKey: 'owner',
    kind: RecordKind.voice,
  );

  final RecordGesturePolicy policy;
  final RecordInputClass input;
  final RecordWidthClass width;

  RecordPhase phase = idle;
  bool canSwitchKind = true;
  RecordDictationOffer offer = RecordDictationOffer.none;
  int now = 1000;
  RecordGestureState state = RecordGestureState.none;
  List<RecordIntent> intents = [];

  RecordGestureProgress get progress => state.progress;

  Duration get _at => Duration(milliseconds: now);

  void add(RecordGestureEvent event) {
    final step = policy.step(
      state,
      event,
      RecordGestureContext(
        phase: phase,
        canSwitchKind: canSwitchKind,
        dictation: offer,
        // 35 % of it is more than 140.
        rowWidth: 420,
        lockHeight: 80,
        width: width,
      ),
    );
    state = step.state;
    intents.addAll(step.intents);
  }

  void down({bool isSecondary = false}) => add(
    RecordGestureEvent.down(at: _at, input: input, isSecondary: isSecondary),
  );

  void move({double left = 0, double up = 0, bool isInside = true}) => add(
    RecordGestureEvent.moved(at: _at, dx: -left, dy: -up, isInside: isInside),
  );

  void release({
    double left = 0,
    double up = 0,
    double leftSpeed = 0,
    double upSpeed = 0,
    bool isInside = true,
  }) => add(
    RecordGestureEvent.up(
      at: _at,
      dx: -left,
      dy: -up,
      vx: -leftSpeed,
      vy: -upSpeed,
      isInside: isInside,
    ),
  );

  void steal() => add(RecordGestureEvent.cancelled(at: _at));

  void tap(RecordButton button) =>
      add(RecordGestureEvent.tapped(button, at: _at));

  void key(RecordKey key, {bool isRepeat = false}) =>
      add(RecordGestureEvent.key(key, at: _at, isRepeat: isRepeat));

  void click({bool isInside = true}) {
    down();
    pass(50);
    release(isInside: isInside);
  }

  /// Lets [milliseconds] pass, waking the policy when it asked for it.
  void pass(int milliseconds) {
    final end = now + milliseconds;
    if (state.wakesAt case final wakesAt? when wakesAt.inMilliseconds <= end) {
      now = wakesAt.inMilliseconds;
      add(RecordGestureEvent.time(at: _at));
    }
    now = end;
  }

  /// Holds the button until it records, with a first move in place.
  void hold() {
    down();
    pass(1000);
    phase = held;
    move();
    intents.clear();
  }

  /// The same, before the session has begun.
  void holdStarting() {
    down();
    pass(350);
    phase = starting;
    move();
    intents.clear();
  }

  /// The intents since the last look, in the table's words.
  String get said {
    final said = intents.map(_word).join(' ');
    intents.clear();
    return said.isEmpty ? '-' : said;
  }

  String _word(RecordIntent intent) => switch (intent) {
    RecordIntent$Start() => 'start',
    RecordIntent$Lock() => 'lock',
    RecordIntent$Resume() => 'resume',
    RecordIntent$Pause() => 'pause',
    RecordIntent$Dictate() => 'dictate',
    RecordIntent$KeepText() => 'keep',
    RecordIntent$SendText() => 'text',
    RecordIntent$SkipLastWords() => 'skip',
    RecordIntent$StopToPreview() => 'preview',
    RecordIntent$Send() => 'send',
    RecordIntent$Cancel() => 'cancel',
    RecordIntent$SwitchKind(:final kind) =>
      kind == phase.kind ? 'same' : 'other',
    RecordIntent$ShowHint(:final hint) => '${hint.name}!',
    RecordIntent$OfferKinds() => 'menu?',
    RecordIntent$AskToDiscard() => 'discard?',
    RecordIntent$TogglePreview() => 'play?',
  };
}

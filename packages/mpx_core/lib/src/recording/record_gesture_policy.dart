import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/recording/record_gesture_event.dart';
import 'package:mpx_core/src/recording/record_gesture_rules.dart';
import 'package:mpx_core/src/recording/record_intent.dart';
import 'package:mpx_core/src/recording/record_phase.dart';
import 'package:mpx_core/src/recording/record_skin_policy.dart';
import 'package:mpx_core/src/recording/record_speech.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';

/// What a gesture policy knows besides the events.
@immutable
final class RecordGestureContext {
  /// Creates a context.
  const RecordGestureContext({
    required this.phase,
    this.canSwitchKind = true,
    this.dictation = RecordDictationOffer.none,
    this.rowWidth = double.infinity,
    this.lockHeight = 0,
    this.width = RecordWidthClass.narrow,
  });

  /// Where the session is now.
  final RecordPhase phase;

  /// Whether the host offers both kinds here.
  final bool canSwitchKind;

  /// What the session offers of dictation here.
  final RecordDictationOffer dictation;

  /// How wide the row is that a recording slides over, in logical pixels.
  final double rowWidth;

  /// How far up the control's lock is full, in logical pixels, for rules that
  /// go by place. 0 when there is no lock.
  final double lockHeight;

  /// How wide the window is now.
  final RecordWidthClass width;
}

/// How far a slide is, for a control to draw.
@immutable
final class RecordGestureProgress {
  /// Creates a progress.
  const RecordGestureProgress({
    this.cancel = 0,
    this.lock = 0,
    this.dictate = 0,
  });

  /// Toward cancel, 0 to 1.
  final double cancel;

  /// Toward the lock, 0 to 1.
  final double lock;

  /// Toward dictation, 0 to 1; more than 0 only while it is aimed at.
  final double dictate;

  @override
  bool operator ==(Object other) =>
      other is RecordGestureProgress &&
      other.cancel == cancel &&
      other.lock == lock &&
      other.dictate == dictate;

  @override
  int get hashCode => Object.hash(cancel, lock, dictate);

  @override
  String toString() =>
      'RecordGestureProgress(cancel: $cancel, lock: $lock, '
      'dictate: $dictate)';
}

/// What a gesture policy gives for one event.
typedef RecordGestureStep = ({
  RecordGestureState state,
  List<RecordIntent> intents,
});

enum _Stage {
  /// No press.
  none,

  /// A press that does not record yet.
  waiting,

  /// A press that holds a recording.
  recording,

  /// A press whose release is a click.
  clicking,

  /// A press that has nothing more to say.
  spent,
}

/// What the phase means to a gesture.
enum _Stand {
  idle,
  starting,
  held,
  locked,
  paused,
  preview,
  dictatingHeld,
  dictatingLocked,
  dictationPaused,

  /// It ends, and waits for its last words.
  waiting,
  busy;

  static _Stand of(RecordPhase phase) => switch (phase) {
    RecordPhase$Idle() => idle,
    RecordPhase$Starting() => starting,
    RecordPhase$RecordingHeld() => held,
    RecordPhase$RecordingLocked() => locked,
    RecordPhase$Paused() => paused,
    RecordPhase$Preview() => preview,
    RecordPhase$DictatingHeld() => dictatingHeld,
    RecordPhase$DictatingLocked() => dictatingLocked,
    RecordPhase$DictationPaused() => dictationPaused,
    RecordPhase$Finishing(speech: _?) => waiting,
    RecordPhase$Finishing() || RecordPhase$Refused() => busy,
  };
}

/// Where a press is: everything a [RecordGesturePolicy] remembers between two
/// events. A control keeps the latest and starts with [none].
@immutable
final class RecordGestureState {
  const RecordGestureState._({
    this.progress = const RecordGestureProgress(),
    this.wakesAt,
    _Stage stage = _Stage.none,
    RecordInputClass input = RecordInputClass.touch,
    Duration pressedAt = Duration.zero,
    Duration? acceptedAt,
    _Stand pressedOn = _Stand.idle,
    bool locks = false,
    (double, double)? origin,
  }) : _stage = stage,
       _input = input,
       _pressedAt = pressedAt,
       _acceptedAt = acceptedAt,
       _pressedOn = pressedOn,
       _locks = locks,
       _origin = origin;

  /// Before the first press.
  static const RecordGestureState none = RecordGestureState._();

  /// How far the slide is. Once the press ended it stands where it ended,
  /// until the next one.
  final RecordGestureProgress progress;

  /// When the policy has to hear [RecordGestureEvent.time] if nothing else
  /// comes before; null when time does not matter.
  final Duration? wakesAt;

  final _Stage _stage;
  final RecordInputClass _input;
  final Duration _pressedAt;

  /// The last press of an idle button that counted.
  final Duration? _acceptedAt;

  /// What the button stood for when it was pressed.
  final _Stand _pressedOn;

  /// Let go upwards while waiting: records on without the press.
  final bool _locks;

  /// Where a slide is measured from; null until it is known.
  final (double, double)? _origin;

  /// Whether the button is pressed and the press still counts.
  bool get isPressed =>
      !_locks &&
      switch (_stage) {
        _Stage.waiting || _Stage.recording || _Stage.clicking => true,
        _Stage.none || _Stage.spent => false,
      };

  @override
  bool operator ==(Object other) =>
      other is RecordGestureState &&
      other.progress == progress &&
      other.wakesAt == wakesAt &&
      other._stage == _stage &&
      other._input == _input &&
      other._pressedAt == _pressedAt &&
      other._acceptedAt == _acceptedAt &&
      other._pressedOn == _pressedOn &&
      other._locks == _locks &&
      other._origin == _origin;

  @override
  int get hashCode => Object.hash(
    progress,
    wakesAt,
    _stage,
    _input,
    _pressedAt,
    _acceptedAt,
    _pressedOn,
    _locks,
    _origin,
  );
}

/// How a platform's pointers and keys become the intents of a recording.
///
/// A plain value and a pure function: [step] takes the state so far, one raw
/// event and the context, and gives the next state and the intents, in the
/// order to carry them out. It owns no timer and calls no session: a control
/// sends [RecordGestureEvent.time] at [RecordGestureState.wakesAt] and does
/// the intents with [RecordIntent.applyTo].
///
/// A control follows one pointer at a time and leaves the others out while
/// it is down.
///
/// `RecordGesturePolicies` has a preset per platform. Change a value of its
/// rules, or call the session's intents from a gesture of your own.
@immutable
final class RecordGesturePolicy {
  /// Creates a policy.
  const RecordGesturePolicy({
    required this.touch,
    required this.mouse,
    this.narrowTouch,
    this.narrowMouse,
    this.keys = const {},
  });

  /// How a finger presses.
  final RecordPressRules touch;

  /// How a mouse presses.
  final RecordPressRules mouse;

  /// How a finger presses in a narrow window; null for [touch].
  final RecordPressRules? narrowTouch;

  /// How a mouse presses in a narrow window; null for [mouse].
  final RecordPressRules? narrowMouse;

  /// The keys that count.
  final Set<RecordKey> keys;

  /// The rules for [input] in a window of [width].
  RecordPressRules rulesFor(RecordInputClass input, RecordWidthClass width) {
    final isNarrow = width == RecordWidthClass.narrow;
    return switch (input) {
      RecordInputClass.touch when isNarrow => narrowTouch ?? touch,
      RecordInputClass.touch => touch,
      RecordInputClass.mouse when isNarrow => narrowMouse ?? mouse,
      RecordInputClass.mouse => mouse,
    };
  }

  /// A copy with the given values replaced. [narrowTouch] and [narrowMouse]
  /// are functions, since null is a value of them.
  RecordGesturePolicy copyWith({
    RecordPressRules? touch,
    RecordPressRules? mouse,
    ValueGetter<RecordPressRules?>? narrowTouch,
    ValueGetter<RecordPressRules?>? narrowMouse,
    Set<RecordKey>? keys,
  }) => RecordGesturePolicy(
    touch: touch ?? this.touch,
    mouse: mouse ?? this.mouse,
    narrowTouch: narrowTouch == null ? this.narrowTouch : narrowTouch(),
    narrowMouse: narrowMouse == null ? this.narrowMouse : narrowMouse(),
    keys: keys ?? this.keys,
  );

  /// What [event] means after [state].
  RecordGestureStep step(
    RecordGestureState state,
    RecordGestureEvent event,
    RecordGestureContext context,
  ) {
    final press = _Press(this, state, context)..take(event);
    return (state: press.state, intents: List.unmodifiable(press.intents));
  }

  @override
  bool operator ==(Object other) =>
      other is RecordGesturePolicy &&
      other.touch == touch &&
      other.mouse == mouse &&
      other.narrowTouch == narrowTouch &&
      other.narrowMouse == narrowMouse &&
      setEquals(other.keys, keys);

  @override
  int get hashCode => Object.hash(
    touch,
    mouse,
    narrowTouch,
    narrowMouse,
    Object.hashAllUnordered(keys),
  );
}

/// What letting go at a place comes to.
enum _Release { plain, cancels, locks, outside }

/// One step under way: the state unpacked, changed by one event.
final class _Press {
  _Press(this.policy, RecordGestureState before, this.context)
    : stage = before._stage,
      input = before._input,
      pressedAt = before._pressedAt,
      acceptedAt = before._acceptedAt,
      pressedOn = before._pressedOn,
      locks = before._locks,
      origin = before._origin,
      progress = before.progress,
      stand = _Stand.of(context.phase);

  final RecordGesturePolicy policy;
  final RecordGestureContext context;
  final List<RecordIntent> intents = [];

  _Stage stage;
  RecordInputClass input;
  Duration pressedAt;
  Duration? acceptedAt;
  _Stand pressedOn;
  bool locks;
  (double, double)? origin;
  RecordGestureProgress progress;

  /// Where the session is, once the intents so far are carried out.
  _Stand stand;

  RecordPressRules get rules => policy.rulesFor(input, context.width);

  RecordGestureState get state => RecordGestureState._(
    progress: progress,
    wakesAt: _wakesAt,
    stage: stage,
    input: input,
    pressedAt: pressedAt,
    acceptedAt: acceptedAt,
    pressedOn: pressedOn,
    locks: locks,
    origin: origin,
  );

  Duration? get _wakesAt => switch ((stage, rules)) {
    (_Stage.waiting, RecordPressRules$Hold(:final hold)) => pressedAt + hold,
    (_Stage.clicking, RecordPressRules$Click(:final menuAfter?))
        when pressedOn == _Stand.idle && context.canSwitchKind =>
      pressedAt + menuAfter,
    _ => null,
  };

  void take(RecordGestureEvent event) {
    if (_wakesAt case final wakesAt? when event.at >= wakesAt) _wake();
    switch (event) {
      case RecordGestureEvent$Down():
        _down(event);
      case RecordGestureEvent$Moved():
        _moved(event);
      case RecordGestureEvent$Up():
        _up(event);
      case RecordGestureEvent$Cancelled():
        _cancelled();
      case RecordGestureEvent$Time():
        break;
      case RecordGestureEvent$Tapped(:final button):
        _tapped(button);
      case RecordGestureEvent$Key(:final key, :final isRepeat):
        if (!isRepeat && policy.keys.contains(key)) _key(key);
    }
  }

  // ---- The press ----

  void _down(RecordGestureEvent$Down event) {
    if (stage != _Stage.none) return;
    input = event.input;
    pressedAt = event.at;
    pressedOn = stand;
    locks = false;
    origin = null;
    progress = const RecordGestureProgress();
    stage = _Stage.spent;
    final rules = this.rules;
    if (event.isSecondary) {
      if (rules is RecordPressRules$Click) _offerKinds();
      return;
    }
    switch (stand) {
      case _Stand.idle:
        if (acceptedAt case final last? when event.at - last < rules.guard) {
          return;
        }
        acceptedAt = event.at;
        switch (rules) {
          case RecordPressRules$Hold(:final holdsOnlyToSwitch):
            stage = _Stage.waiting;
            if (holdsOnlyToSwitch && !context.canSwitchKind) _wake();
          case RecordPressRules$Click():
            stage = _Stage.clicking;
        }
      case _Stand.locked || _Stand.dictatingLocked:
        if (rules case RecordPressRules$Hold(sendsOnPress: true)) {
          intents.add(_sends);
        } else {
          stage = _Stage.clicking;
        }
      case _Stand.paused || _Stand.preview || _Stand.dictationPaused:
        stage = _Stage.clicking;
      case _Stand.starting ||
          _Stand.held ||
          _Stand.dictatingHeld ||
          _Stand.waiting ||
          _Stand.busy:
        break;
    }
  }

  /// The press was held long enough.
  void _wake() {
    if (stage == _Stage.clicking) {
      stage = _Stage.spent;
      return _offerKinds();
    }
    if (stand != _Stand.idle) {
      stage = locks ? _Stage.none : _Stage.spent;
      return;
    }
    intents.add(_starts);
    stand = _Stand.starting;
    if (locks) return _lock(_Stage.none);
    stage = _Stage.recording;
  }

  void _offerKinds() {
    if (stand == _Stand.idle && context.canSwitchKind) {
      intents.add(const RecordIntent.offerKinds());
    }
  }

  void _moved(RecordGestureEvent$Moved event) {
    if (locks) return;
    final RecordSlideRules slide;
    switch (rules) {
      case RecordPressRules$Hold(slide: final rules):
        slide = rules;
      case RecordPressRules$Click():
        return;
    }
    switch (stage) {
      case _Stage.waiting:
        if (slide case RecordSlideRules$ByDistance(countsWhileWaiting: true)) {
          break;
        }
        return;
      case _Stage.recording:
        if (_holds) break;
        stage = _Stage.spent;
        return;
      case _Stage.none || _Stage.clicking || _Stage.spent:
        return;
    }
    switch (slide) {
      case RecordSlideRules$ByDistance(:final dictates):
        if (_aim(dictates, event)) return;
        final (left, up) = _way(slide, event.dx, event.dy, begins: true);
        progress = RecordGestureProgress(
          cancel: _share(left, slide.cancelWay(context.rowWidth)),
          lock: _share(up, slide.lockFullAt),
        );
        if (progress.cancel >= 1) return _cancel();
        if (up >= slide.lockAt && progress.cancel <= slide.lockUnder)
          _slideUp();
      case RecordSlideRules$ByPlace():
        progress = RecordGestureProgress(
          cancel: event.isInside ? 0 : 1,
          lock: _share(-event.dy, context.lockHeight),
        );
        if (progress.lock >= 1) _slideUp();
    }
  }

  /// Follows a slide toward dictation; false when it is not one.
  bool _aim(RecordDictationAim? aim, RecordGestureEvent$Moved event) {
    if (aim == null ||
        context.dictation != RecordDictationOffer.slide ||
        context.phase.kind != RecordKind.voice ||
        stage != _Stage.recording ||
        stand == _Stand.dictatingHeld) {
      return false;
    }
    final (left, up) = (-event.dx, -event.dy);
    final off = (math.atan2(up, left) * 180 / math.pi - 45).abs();
    final aims = progress.dictate > 0;
    if (off > (aims ? aim.keepsWithin : aim.within) ||
        math.sqrt(left * left + up * up) < (aims ? aim.keepsFrom : aim.from)) {
      return false;
    }
    // The slide goes on from where it stands, should it stop aiming.
    progress = RecordGestureProgress(
      cancel: progress.cancel,
      lock: progress.lock,
      dictate: _share((left + up) / math.sqrt2, aim.commitsAt),
    );
    if (progress.dictate >= 1) {
      intents.add(const RecordIntent.dictate());
      stage = _Stage.spent;
    }
    return true;
  }

  /// Slid as far as a slide goes, still pressed.
  void _slideUp() {
    if (stage == _Stage.waiting) {
      locks = true;
    } else {
      _lock(_Stage.spent);
    }
  }

  void _up(RecordGestureEvent$Up event) {
    // Let go already: this is the release of a press that locks.
    if (locks) return;
    switch ((stage, rules)) {
      case (_Stage.waiting, final RecordPressRules$Hold rules)
          when stand == _Stand.idle:
        final counts = switch (rules.slide) {
          RecordSlideRules$ByDistance(:final countsWhileWaiting) =>
            countsWhileWaiting,
          RecordSlideRules$ByPlace() => true,
        };
        stage = _Stage.none;
        switch (counts ? _release(rules.slide, event) : _Release.plain) {
          case _Release.plain:
            _tap(rules);
          case _Release.cancels || _Release.outside:
            break;
          case _Release.locks:
            locks = true;
            stage = _Stage.waiting;
        }
      case (_Stage.recording, final RecordPressRules$Hold rules) when _holds:
        // Aimed at dictation and not there yet: nothing else was meant.
        final release = progress.dictate > 0
            ? _Release.plain
            : _release(rules.slide, event);
        switch (release) {
          case _Release.plain:
            intents.add(
              stand == _Stand.dictatingHeld
                  ? const RecordIntent.keepText()
                  : const RecordIntent.send(),
            );
            if (event.at - pressedAt < rules.tapWithin) _tap(rules);
          case _Release.cancels || _Release.outside:
            intents.add(const RecordIntent.cancel());
          case _Release.locks:
            intents.add(const RecordIntent.lock());
        }
        stage = _Stage.none;
      case (_Stage.clicking, _) when event.isInside && stand == pressedOn:
        stage = _Stage.none;
        if (stand != _Stand.idle) {
          intents.add(_sends);
        } else {
          intents.addAll([_starts, const RecordIntent.lock()]);
        }
      case _:
        stage = _Stage.none;
    }
  }

  void _tap(RecordPressRules$Hold rules) {
    if (context.canSwitchKind) {
      intents
        ..add(RecordIntent.switchKind(_other(context.phase.kind)))
        ..add(RecordIntent.showHint(rules.tapHint));
    } else {
      intents.add(const RecordIntent.showHint(RecordHint.hold));
    }
  }

  void _cancelled() {
    if (locks) return;
    if (stage == _Stage.recording && _holds) {
      final locksIt = switch (rules) {
        // Nothing is recorded yet that a lock could save.
        _ when stand == _Stand.starting => false,
        RecordPressRules$Hold(
          slide: RecordSlideRules$ByDistance(:final stolenLocksUnder),
        ) =>
          progress.cancel <= stolenLocksUnder,
        _ => true,
      };
      intents.add(
        locksIt ? const RecordIntent.lock() : const RecordIntent.cancel(),
      );
    }
    stage = _Stage.none;
  }

  /// Whether the recording this press began still hangs on it.
  bool get _holds => switch (stand) {
    _Stand.starting => switch (context.phase) {
      RecordPhase$Starting(:final isLocked) => !isLocked,
      _ => true,
    },
    _Stand.held || _Stand.dictatingHeld => true,
    _ => false,
  };

  /// What pressing the idle button begins.
  RecordIntent get _starts =>
      context.dictation == RecordDictationOffer.hold &&
          context.phase.kind == RecordKind.voice
      ? const RecordIntent.dictate()
      : const RecordIntent.start();

  /// What the button of something that stands by itself sends.
  RecordIntent get _sends => switch (stand) {
    _Stand.dictatingLocked ||
    _Stand.dictationPaused => const RecordIntent.sendText(),
    _ => const RecordIntent.send(),
  };

  void _cancel() {
    if (stage == _Stage.recording) intents.add(const RecordIntent.cancel());
    stage = _Stage.spent;
  }

  void _lock(_Stage next) {
    intents.add(const RecordIntent.lock());
    locks = false;
    stage = next;
  }

  // ---- The slide ----

  /// How far left and up [dx], [dy] is, by the rules of [slide].
  (double, double) _way(
    RecordSlideRules$ByDistance slide,
    double dx,
    double dy, {
    bool begins = false,
  }) {
    if (!slide.fromFirstMove) return (-dx, -dy);
    if (begins) origin ??= (dx, dy);
    final (x, y) = origin ?? (dx, dy);
    return (x - dx, y - dy);
  }

  static double _share(double way, double whole) =>
      whole <= 0 ? 0 : (way / whole).clamp(0, 1).toDouble();

  _Release _release(RecordSlideRules slide, RecordGestureEvent$Up event) {
    switch (slide) {
      case RecordSlideRules$ByPlace():
        return event.isInside ? _Release.plain : _Release.outside;
      case RecordSlideRules$ByDistance(
        :final flick,
        :final releaseLocksAt,
        :final releaseCancels,
      ):
        var (left, up) = _way(slide, event.dx, event.dy);
        if (slide.keepsLargerAxis) {
          if (left.abs() > up.abs()) {
            up = 0;
          } else {
            left = 0;
          }
        }
        final cancel = _share(left, slide.cancelWay(context.rowWidth));
        if (cancel >= releaseCancels || _isFlick(-event.vx, flick)) {
          return _Release.cancels;
        }
        if (_isFlick(-event.vy, flick) ||
            (releaseLocksAt != null && up >= releaseLocksAt)) {
          return _Release.locks;
        }
        return _Release.plain;
    }
  }

  static bool _isFlick(double speed, double? flick) =>
      flick != null && speed >= flick;

  // ---- Other buttons and keys ----

  void _tapped(RecordButton button) {
    final intent = switch ((button, stand)) {
      (
        RecordButton.cancel,
        _Stand.starting ||
            _Stand.held ||
            _Stand.locked ||
            _Stand.paused ||
            _Stand.preview ||
            _Stand.dictatingHeld ||
            _Stand.dictatingLocked ||
            _Stand.dictationPaused ||
            _Stand.waiting,
      ) =>
        const RecordIntent.cancel(),
      (RecordButton.pause, _Stand.locked) => const RecordIntent.stopToPreview(),
      (RecordButton.pause, _Stand.dictatingLocked) =>
        const RecordIntent.pause(),
      (
        RecordButton.pause,
        _Stand.paused || _Stand.preview || _Stand.dictationPaused,
      ) =>
        const RecordIntent.resume(),
      _ => null,
    };
    if (intent == null) return;
    intents.add(intent);
    _giveUpPress();
  }

  void _key(RecordKey key) {
    switch ((key, stand)) {
      case (RecordKey.recordVoice, _Stand.idle):
        _recordByKey(RecordKind.voice);
      case (RecordKey.recordRound, _Stand.idle):
        _recordByKey(RecordKind.round);
      case (
        RecordKey.submit,
        _Stand.locked ||
            _Stand.paused ||
            _Stand.preview ||
            _Stand.dictatingLocked ||
            _Stand.dictationPaused,
      ):
        intents.add(_sends);
      case (RecordKey.togglePreview, _Stand.preview):
        intents.add(const RecordIntent.togglePreview());
      case (
        RecordKey.dismiss,
        _Stand.held ||
            _Stand.locked ||
            _Stand.paused ||
            _Stand.preview ||
            _Stand.dictatingHeld ||
            _Stand.dictatingLocked ||
            _Stand.dictationPaused,
      ):
        intents.add(const RecordIntent.askToDiscard());
      case _:
        break;
    }
  }

  void _recordByKey(RecordKind kind) {
    if (context.phase.kind != kind) {
      if (!context.canSwitchKind) return;
      intents.add(RecordIntent.switchKind(kind));
    }
    final dictates =
        kind == RecordKind.voice &&
        context.dictation == RecordDictationOffer.hold;
    intents.addAll([
      if (dictates)
        const RecordIntent.dictate()
      else
        const RecordIntent.start(),
      const RecordIntent.lock(),
    ]);
    _giveUpPress();
  }

  void _giveUpPress() {
    if (stage == _Stage.none) return;
    stage = locks ? _Stage.none : _Stage.spent;
    locks = false;
  }

  static RecordKind _other(RecordKind kind) => switch (kind) {
    RecordKind.voice => RecordKind.round,
    RecordKind.round => RecordKind.voice,
  };
}

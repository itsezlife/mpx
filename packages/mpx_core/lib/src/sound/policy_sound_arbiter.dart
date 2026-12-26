import 'dart:async';

import 'package:mpx_core/src/sound/ear/raise_detector.dart';
import 'package:mpx_core/src/sound/sound_arbiter.dart';
import 'package:mpx_core/src/sound/sound_arbitration_policy.dart';
import 'package:mpx_core/src/sound/sound_cell.dart';
import 'package:mpx_core/src/sound/sound_claim.dart';
import 'package:mpx_core/src/sound/sound_hands.dart';
import 'package:mpx_core/src/sound/sound_holding_policy.dart';
import 'package:mpx_core/src/sound/sound_inputs.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';
import 'package:mpx_core/src/sound/sound_output.dart';
import 'package:mpx_core/src/sound/sound_policy.dart';
import 'package:mpx_core/src/sound/sound_verdict.dart';

/// The [SoundArbiter] that follows a [SoundPolicy] and works through a
/// [SoundHands]. A host creates one per app.
///
/// A change is made to the whole state first and told to the participants
/// after, so a participant that files, answers or disposes from inside a
/// callback always meets a settled state.
final class PolicySoundArbiter implements SoundArbiter {
  /// Creates an arbiter over [hands], which it owns.
  ///
  /// [readInputs] answers the host's user settings and is asked each time a
  /// rule needs them; call [inputsChanged] when one that a standing claim
  /// depends on changed (a chosen device). [startTimer] makes the release
  /// timer.
  ///
  /// [ear] tells when the phone is at the ear, and is owned by the arbiter
  /// too; the hands then read no sensor. Without it the hands' own is taken at
  /// its word: near is at the ear, a raise at rest starts nothing and the
  /// screen is left alone.
  PolicySoundArbiter({
    required SoundPolicy policy,
    required SoundHands hands,
    RaiseDetector? ear,
    SoundInputs Function() readInputs = _noInputs,
    Timer Function(Duration delay, void Function() callback) startTimer =
        Timer.new,
  }) : _policy = policy,
       _hands = hands,
       _ear = ear,
       _readInputs = readInputs,
       _startTimer = startTimer {
    _signals = _hands.signals.listen(_onSignal);
    _ear?.addEarListener(_earMoved);
    // A short sound may come before the first holder and must already find
    // the platform at rest.
    if (_hasResting) {
      _needsRest = true;
      _releaseIn(Duration.zero);
    }
    _ear?.use(_raiseUse());
  }

  static SoundInputs _noInputs() => const SoundInputs();

  final SoundPolicy _policy;
  final SoundHands _hands;
  final RaiseDetector? _ear;
  final SoundInputs Function() _readInputs;
  final Timer Function(Duration, void Function()) _startTimer;
  late final StreamSubscription<SoundSignal> _signals;

  /// Every claim that is not over, in the order filed; passing ones apart.
  final List<_Entry> _entries = [];
  final List<_Entry> _passing = [];

  final _Listeners _holdersListeners = _Listeners();
  final _Listeners _microphoneListeners = _Listeners();
  final _Listeners _resetListeners = _Listeners();

  List<SoundClaim> _holders = const [];
  List<_Entry> _toldHolders = const [];
  bool _toldMicrophone = false;

  /// The lasting events that go on now.
  final Set<SoundSystemEvent> _lasting = {};
  bool _near = false;
  bool _headset = false;

  /// What the platform is known to be, or null when that is not known.
  SoundDecision? _applied;

  /// The decision the platform last refused, so a refusal without a claim to
  /// blame is not asked for again and again.
  SoundDecision? _failed;

  /// Whether another app has the sound for good.
  bool _lost = false;

  /// How often the system took the sound, to tell a grant that was
  /// overtaken.
  int _takes = 0;

  /// Whether the platform was asked for the sound since it last rested.
  bool _needsRest = false;
  bool _applying = false;
  bool _tellsReset = false;
  Timer? _release;
  Timer? _reset;
  bool _releaseDue = false;
  bool _lastWasCapture = false;

  /// What the hands were told to pause by themselves.
  Map<SoundSystemEvent, Set<int>> _armed = const {};

  bool _telling = false;
  bool _disposed = false;

  /// Whether the system took the sound. Only a claim that wants to start
  /// takes it back; what merely went on (a recording) does not.
  bool get _taken => _lost || _lasting.any((event) => event.takesSound);

  bool get _hasResting => _policy.holding.resting != SoundResting.unchanged;

  @override
  List<SoundClaim> get holders => _holders;

  @override
  bool get microphoneRecords => _toldMicrophone;

  @override
  bool get otherAppPlays => _lasting.contains(SoundSystemEvent.anotherApp);

  @override
  void addHoldersListener(void Function() listener) =>
      _holdersListeners.add(listener);

  @override
  void removeHoldersListener(void Function() listener) =>
      _holdersListeners.remove(listener);

  @override
  void addMicrophoneListener(void Function() listener) =>
      _microphoneListeners.add(listener);

  @override
  void removeMicrophoneListener(void Function() listener) =>
      _microphoneListeners.remove(listener);

  @override
  void addResetListener(void Function() listener) =>
      _resetListeners.add(listener);

  @override
  void removeResetListener(void Function() listener) =>
      _resetListeners.remove(listener);

  /// Reads the host's settings again for the claims that stand: a device the
  /// user chose, a switch that allows the ear.
  void inputsChanged() => _settle();

  /// Ends every claim without a verdict and gives the platform's sound back.
  /// Idempotent. A claim filed later is refused.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _release?.cancel();
    _reset?.cancel();
    for (final entry in [..._entries, ..._passing]) {
      entry.isOver = true;
    }
    _entries.clear();
    _passing.clear();
    _holders = const [];
    _toldMicrophone = false;
    // First, as it may keep the screen dark.
    final ear = _ear?.dispose();
    await _signals.cancel();
    await ear;
    await _hands.dispose();
  }

  // --- Participants ---

  @override
  SoundHandle file(
    SoundClaim claim, {
    void Function(SoundVerdict verdict)? onVerdict,
    void Function(SoundOutput output)? onOutput,
  }) {
    final entry = _Entry(this, claim, onVerdict, onOutput);
    if (_disposed) {
      return entry
        ..isOver = true
        ..verdict = const SoundVerdict.refused(SoundRefusal.activationFailed);
    }
    entry.toldOutput = entry.output = _outputOf(claim);
    if (claim.kind.isPassing) {
      _filePassing(entry);
    } else {
      _arrive(entry);
    }
    _settle(filing: entry);
    entry.told = entry.verdict;
    return entry;
  }

  void _filePassing(_Entry entry) {
    final inputs = _inputs;
    final cells = {
      for (final holder in _entries)
        if (holder.stage != _Stage.queued)
          holder: _cell(entry.claim.kind, holder, inputs),
    };
    for (final cell in cells.values) {
      if (cell case SoundCell$Refuse(:final reason)) {
        entry
          ..verdict = SoundVerdict.refused(reason)
          ..isOver = true;
        return;
      }
    }
    entry
      ..stage = _Stage.on
      ..verdict = const SoundVerdict.goOn();
    _passing.add(entry);
    cells.forEach((holder, cell) => _duckOnly(holder, entry, cell));
  }

  /// Whatever its cell says, a passing claim only ever ducks a holder.
  void _duckOnly(_Entry holder, _Entry passing, SoundCell cell) {
    if (cell is SoundCell$Duck) holder.imposed[passing] = cell;
  }

  /// Files [entry] among the holders, or files it again after a wait.
  void _arrive(_Entry entry) {
    final inputs = _inputs;
    final kind = entry.claim.kind;
    final cells = {
      for (final holder in _entries)
        if (!identical(holder, entry) && holder.stage != _Stage.queued)
          holder: _cell(kind, holder, inputs),
    };
    for (final cell in cells.values) {
      if (cell case SoundCell$Refuse(:final reason)) {
        _refuse(entry, reason);
        return;
      }
    }
    if (!_entries.contains(entry)) _entries.add(entry);
    entry.verdict = const SoundVerdict.wait();
    if (cells.values.any((cell) => cell is SoundCell$Wait)) {
      entry.stage = _Stage.queued;
      return;
    }
    // The newest is last, also when it had to wait.
    _entries
      ..remove(entry)
      ..add(entry);
    entry.stage = _Stage.pending;
    for (final MapEntry(key: holder, value: cell) in cells.entries) {
      if (cell is SoundCell$EnterDucked) {
        entry.imposed[holder] = SoundCell$Duck(
          cell.level,
          down: cell.down,
          up: cell.up,
        );
      } else {
        _impose(holder, entry, cell);
      }
      if (holder.owesAnswer) entry.awaits.add(holder);
    }
    for (final passing in _passing) {
      _duckOnly(entry, passing, _cell(passing.claim.kind, entry, inputs));
    }
  }

  void _refuse(_Entry entry, SoundRefusal reason) =>
      _end(entry, SoundVerdict.refused(reason));

  /// Ends [entry], which has yet to hear why.
  void _end(_Entry entry, SoundVerdict verdict) {
    entry.verdict = verdict;
    _ended.add(entry);
    _leave(entry);
  }

  void _answer(_Entry entry, SoundAnswer answer) {
    if (entry.isOver || _disposed) return;
    final verdict = entry.verdict;
    final owed = entry.owesAnswer;
    entry.owesAnswer = false;
    _stopAwaiting(entry);
    if (verdict is SoundVerdict$Stop) {
      _leave(entry);
    } else if (answer == SoundAnswer.refused && entry.maySound) {
      _refuse(entry, SoundRefusal.activationFailed);
    } else if (answer != SoundAnswer.done) {
      entry
        ..isSilent = true
        ..isResuming = false;
    } else if (!owed && entry.maySound && entry.isSilent) {
      entry.isSilent = false;
      if (verdict == const SoundVerdict.goOn(playing: false)) {
        // Its own doing, so nothing it has to be told.
        entry.told = entry.verdict = const SoundVerdict.goOn();
      }
    }
    _settle();
  }

  void _stopAwaiting(_Entry entry) {
    for (final other in _entries) {
      other.awaits.remove(entry);
    }
  }

  void _dispose(_Entry entry) {
    if (entry.isOver) return;
    _leave(entry);
    _settle();
  }

  /// Takes [entry] out, and what it imposed with it.
  void _leave(_Entry entry) {
    if (entry.isOver) return;
    entry.isOver = true;
    _passing.remove(entry);
    if (_entries.remove(entry) && entry.wasAdmitted) {
      _lastWasCapture = entry.claim.kind.usesMicrophone;
    }
    for (final other in _entries) {
      other.awaits.remove(entry);
      _lift(other, entry);
    }
    [
      for (final other in _entries)
        if (other.stage == _Stage.queued) other,
    ].forEach(_arrive);
  }

  // --- What one does to another ---

  SoundCell _cell(SoundArrival arriving, _Entry holder, SoundInputs inputs) =>
      _policy.arbitration.cell(arriving, holder.claim.kind, inputs);

  /// Makes [holder] do what [cell] says for as long as [source] (a claim or a
  /// lasting event) is there.
  void _impose(_Entry holder, Object source, SoundCell cell) {
    switch (cell) {
      case SoundCell$Duck():
        holder.imposed[source] = cell;
      case SoundCell$Pause():
        holder.imposed[source] = cell;
        if (holder.verdict is SoundVerdict$Stop) return;
        if (!holder.isPaused) {
          holder
            ..isPaused = true
            ..duck = null
            ..owesAnswer = holder.wasAdmitted;
          _admitPaused(holder);
        }
        holder
          ..isResuming = false
          ..verdict = SoundVerdict.pause(after: holder.after);
      case SoundCell$Stop(:final fade):
        if (!holder.wasAdmitted) {
          _end(holder, SoundVerdict.stop(fade: fade));
          return;
        }
        // One that is paused already is silent, and has no fade to make.
        holder
          ..verdict = SoundVerdict.stop(
            fade: holder.isPaused ? Duration.zero : fade,
          )
          ..isResuming = false
          ..owesAnswer = true;
      case SoundCell$Beside() ||
          SoundCell$EnterDucked() ||
          SoundCell$Wait() ||
          SoundCell$Refuse() ||
          SoundCell$When():
        break;
    }
  }

  /// A claim paused before it ever sounded holds its place as a paused
  /// holder.
  void _admitPaused(_Entry entry) {
    if (entry.stage == _Stage.on) return;
    entry
      ..stage = _Stage.on
      ..wasAdmitted = true
      ..awaits.clear();
  }

  /// Ends what [source] imposed on [holder].
  void _lift(_Entry holder, Object source) {
    final cell = holder.imposed.remove(source);
    if (cell is! SoundCell$Pause || !holder.isPaused) return;
    switch (cell.after) {
      case SoundAfter.nothing:
        holder.staysPaused = true;
      case SoundAfter.comesBackPaused:
        holder.comesBackPaused = true;
      case SoundAfter.comesBackPlaying:
        break;
    }
    if (holder.verdict is SoundVerdict$Stop) return;
    if (holder.staysPaused ||
        holder.imposed.values.any((cell) => cell is SoundCell$Pause)) {
      holder.verdict = SoundVerdict.pause(after: holder.after);
      return;
    }
    if (holder.isSilent || holder.comesBackPaused) {
      holder
        ..isPaused = false
        ..isSilent = true
        ..comesBackPaused = false
        ..owesAnswer = false
        ..verdict = const SoundVerdict.goOn(playing: false);
      _stopAwaiting(holder);
    } else {
      holder.isResuming = true;
    }
  }

  // --- The platform ---

  void _onSignal(SoundSignal signal) {
    if (_disposed) return;
    switch (signal) {
      case SoundSignal$Began(:final event, :final paused):
        _began(event);
        for (final entry in _entries) {
          if (paused.contains(entry.outputId)) entry.isPausedAhead = true;
        }
      case SoundSignal$Ended(:final event):
        if (!_lasting.remove(event)) return;
        for (final entry in [..._entries]) {
          _lift(entry, event);
        }
      case SoundSignal$Near(:final near):
        if (near == _near) return;
        _near = near;
        if (!near && _policy.routes.pausesWhenAway) _leftEar();
        if (near && _policy.routes.playsAtEar) _cameToEar();
      case SoundSignal$Headset(:final connected):
        _headset = connected;
    }
    _settle();
  }

  void _began(SoundSystemEvent event) {
    if (event.isLasting && !_lasting.add(event)) return;
    if (event.takesSound) {
      _applied = null;
      _lost = _lost || !event.isLasting;
      _takes++;
    }
    final inputs = _inputs;
    for (final entry in [..._entries]) {
      if (entry.isOver || entry.stage == _Stage.queued) continue;
      _impose(entry, event, _cell(event, entry, inputs));
      if (event.isLasting) continue;
      _lift(entry, event);
    }
    if (event.takesSound) {
      for (final entry in _entries) {
        // It has to file anew to sound, so it no longer keeps the platform.
        final isFinal =
            entry.staysPaused ||
            entry.imposed[event] == const SoundCell.pause();
        if (isFinal) entry.lostPlatform = true;
      }
    }
    switch (event) {
      case SoundSystemEvent.servicesReset:
        _applied = null;
        _needsRest = _needsRest || _hasResting;
        _reset?.cancel();
        _reset = _startTimer(_policy.holding.reapplyAfterReset, () {
          _reset = null;
          _tellsReset = true;
          // Nothing to wait for: the platform rests nowhere now.
          _cancelRelease();
          _releaseDue = true;
          _settle();
        });
      case SoundSystemEvent.outputGone:
        // What plays on has to be attached to the output that is left.
        if (!_taken) _applied = null;
      case SoundSystemEvent.interruption ||
          SoundSystemEvent.lostForGood ||
          SoundSystemEvent.lostBriefly ||
          SoundSystemEvent.duckRequest ||
          SoundSystemEvent.anotherApp ||
          SoundSystemEvent.anotherTab:
        break;
    }
  }

  void _earMoved() => _onSignal(SoundSignal.near(near: _ear!.isAtEar));

  /// What the phone at the ear is for now.
  RaiseUse _raiseUse() {
    final use = _wantedUse();
    // What took the sound may be a phone call: nothing comes to the ear then,
    // and what was there already is there afterwards.
    final isTaken = _lasting.any((event) => event.takesSound);
    if (!isTaken) return use;
    return use != RaiseUse.start && _near ? use : RaiseUse.none;
  }

  RaiseUse _wantedUse() {
    final inputs = _inputs;
    final live = [
      for (final entry in _entries)
        if (entry.stage != _Stage.queued && entry.verdict is! SoundVerdict$Stop)
          entry,
    ];
    if (live.isEmpty) {
      return _policy.routes.startsByRaise(inputs, headset: _headset)
          ? RaiseUse.start
          : RaiseUse.none;
    }
    bool follows(_Entry entry) =>
        _policy.routes.followsNear(entry.claim, inputs, headset: _headset);
    // What sounds, else what is paused and would sound there.
    final sounding = live.where((entry) => !entry.isPaused && !entry.isSilent);
    final now = sounding.isEmpty
        ? live.where(follows).lastOrNull
        : sounding.last;
    if (now == null || !follows(now)) return RaiseUse.none;
    return now.claim.kind.isRecording ? RaiseUse.record : RaiseUse.listen;
  }

  /// Lets what was left paused for good go on when its participant wants it,
  /// unless something still keeps it from sounding.
  void _cameToEar() {
    if (_taken) return;
    final inputs = _inputs;
    for (final entry in _entries) {
      if (!entry.staysPaused || entry.lostPlatform) continue;
      if (entry.verdict is! SoundVerdict$Pause) continue;
      if (entry.imposed.values.any((cell) => cell is SoundCell$Pause)) continue;
      if (!_policy.routes.followsNear(entry.claim, inputs, headset: _headset)) {
        continue;
      }
      entry
        ..isPaused = false
        ..isSilent = true
        ..staysPaused = false
        ..owesAnswer = false
        ..verdict = const SoundVerdict.goOn(playing: false);
      _stopAwaiting(entry);
    }
  }

  void _leftEar() {
    final inputs = _inputs;
    for (final entry in [..._entries]) {
      if (!entry.maySound || entry.isSilent) continue;
      if (!_policy.routes.followsNear(entry.claim, inputs, headset: _headset)) {
        continue;
      }
      if (entry.claim.kind.isRecording) {
        _impose(entry, this, const SoundCell.stop());
      } else {
        _impose(entry, this, const SoundCell.pause());
        _lift(entry, this);
      }
    }
  }

  SoundInputs get _inputs => _readInputs().over(_policy.switches);

  SoundOutput _outputOf(SoundClaim claim) =>
      _policy.routes.outputOf(claim, _inputs, near: _near, headset: _headset);

  SoundDecision _decide(List<_Entry> sounding) {
    final inputs = _inputs;
    final routes = _policy.routes;
    final arbitration = _policy.arbitration;
    var stance = SoundStance.mix;
    for (final entry in sounding) {
      stance = stance.strongest(
        arbitration.stanceOf(
          entry.claim.kind,
          inputs,
          atEar: entry.output is SoundOutput$Earpiece,
        ),
      );
    }
    return SoundDecision.hold(
      kinds: [for (final entry in sounding) entry.claim.kind],
      stance: stance,
      output: sounding.last.output,
      input: sounding.any((entry) => entry.claim.needsMicrophone)
          ? routes.inputOf(inputs)
          : null,
      watchesNear:
          _ear == null &&
          sounding.any(
            (entry) =>
                routes.followsNear(entry.claim, inputs, headset: _headset),
          ),
      pausesOtherTabs: arbitration.pausesOtherTabs,
    );
  }

  /// Tells the hands which outputs each event would pause now.
  void _arm() {
    final hands = _hands;
    if (hands is! SoundReflexHands) return;
    final sounding = {
      for (final entry in _entries)
        if (entry.maySound && !entry.isSilent) ?entry.outputId: entry,
    };
    final inputs = _inputs;
    final pauses = <SoundSystemEvent, Set<int>>{};
    for (final event in SoundSystemEvent.values) {
      final outputs = {
        for (final MapEntry(key: id, value: entry) in sounding.entries)
          if (_cell(event, entry, inputs)
              case SoundCell$Pause() || SoundCell$Stop())
            id,
      };
      if (outputs.isNotEmpty) pauses[event] = outputs;
    }
    if (_sameArmed(pauses, _armed)) return;
    _armed = pauses;
    unawaited(hands.arm(pauses));
  }

  static bool _sameArmed(
    Map<SoundSystemEvent, Set<int>> a,
    Map<SoundSystemEvent, Set<int>> b,
  ) =>
      a.length == b.length &&
      a.entries.every((entry) {
        final other = b[entry.key];
        return other != null &&
            other.length == entry.value.length &&
            other.containsAll(entry.value);
      });

  /// Brings levels, the platform and what everyone was told in line with the
  /// state. Called after every change.
  void _settle({_Entry? filing}) {
    if (_disposed) return;
    for (final entry in _entries) {
      entry.output = _outputOf(entry.claim);
    }
    _movePlatform();
    _setLevels();
    _tell(filing);
    if (_disposed || _telling) return;
    _arm();
    _ear?.use(_raiseUse());
  }

  void _movePlatform() {
    if (_applying) return;
    final starting = [
      for (final entry in _entries)
        if (entry.wantsStart) entry,
    ];
    final sounding = [
      for (final entry in _entries)
        if (entry.wantsStart || (entry.maySound && !entry.isSilent)) entry,
    ];
    final SoundDecision wanted;
    if (sounding.isNotEmpty) {
      _cancelRelease();
      if (_taken && starting.isEmpty) return;
      wanted = _decide(sounding);
    } else {
      final kept = [
        for (final entry in _entries)
          if (entry.stage == _Stage.on && !entry.lostPlatform) entry,
      ];
      final waiting = _entries.any((entry) => entry.stage == _Stage.pending);
      if (waiting || (kept.isNotEmpty && _policy.holding.holdsWhilePaused)) {
        _cancelRelease();
        // Nothing to keep up to date while the platform is not the app's.
        if (kept.isEmpty || _applied is! SoundDecision$Hold) return;
        wanted = _decide(kept);
      } else {
        if (!_needsRest) return;
        if (!_releaseDue) {
          if (_release == null) {
            _releaseIn(
              _lastWasCapture
                  ? _policy.holding.releaseAfterCapture
                  : _policy.holding.releaseAfterPlayback,
            );
          }
          return;
        }
        wanted = SoundDecision.rest(_policy.holding.resting);
      }
    }
    if (_reset != null) return;
    _releaseDue = false;
    if (wanted == _applied) {
      starting.forEach(_start);
      return;
    }
    if (starting.isEmpty && wanted == _failed) return;
    _applying = true;
    unawaited(_apply(wanted, starting));
  }

  Future<void> _apply(SoundDecision wanted, List<_Entry> starting) async {
    final takes = _takes;
    _needsRest = wanted is SoundDecision$Hold;
    SoundApplied result;
    try {
      result = await _hands.apply(wanted);
    } on Object catch (error, stackTrace) {
      // Against the contract of [SoundHands]; the claims still get a typed
      // answer, and the defect is not lost.
      result = SoundApplied.failed;
      Zone.current.handleUncaughtError(error, stackTrace);
    }
    _applying = false;
    if (_disposed) return;
    // Only those that still want what was asked for them.
    final asked = [
      for (final entry in starting)
        if (entry.wantsStart) entry,
    ];
    switch (result) {
      case SoundApplied.done:
        _failed = null;
        // Taken while it was being given: ask again for who still wants it.
        if (takes == _takes) {
          _applied = wanted;
          if (asked.isNotEmpty) _tookBack();
          asked.forEach(_start);
        }
      case SoundApplied.failed:
        _applied = null;
        _failed = wanted;
        for (final entry in asked) {
          if (entry.isResuming) {
            entry
              ..isResuming = false
              ..staysPaused = true
              ..lostPlatform = true;
          } else {
            _refuse(entry, SoundRefusal.activationFailed);
          }
        }
    }
    _settle();
  }

  /// The platform gave the sound to a claim that asked: what had taken it
  /// before is over, reported or not.
  void _tookBack() {
    _lost = false;
    for (final event in [..._lasting]) {
      if (event == SoundSystemEvent.anotherApp) continue;
      _lasting.remove(event);
      for (final entry in [..._entries]) {
        _lift(entry, event);
      }
    }
  }

  void _start(_Entry entry) {
    _lastWasCapture = entry.claim.kind.usesMicrophone;
    entry
      ..stage = _Stage.on
      ..wasAdmitted = true
      ..isPaused = false
      ..isResuming = false
      ..isSilent = false
      ..comesBackPaused = false
      ..lostPlatform = false
      ..owesAnswer = false
      ..duck = null
      ..verdict = const SoundVerdict.goOn();
  }

  void _releaseIn(Duration delay) => _release = _startTimer(delay, () {
    _release = null;
    _releaseDue = true;
    _settle();
  });

  void _cancelRelease() {
    _release?.cancel();
    _release = null;
    _releaseDue = false;
  }

  // --- Telling ---

  void _setLevels() {
    for (final entry in _entries) {
      // What is silent hears of a duck once it sounds again.
      if (!entry.maySound || entry.isSilent || !entry.verdictSounds) continue;
      SoundCell$Duck? lowest;
      entry.imposed.forEach((source, cell) {
        if (cell is! SoundCell$Duck) return;
        // A claim that is silent itself ducks nobody.
        if (source is _Entry && (!source.maySound || source.isSilent)) return;
        if (lowest == null || cell.level < lowest!.level) lowest = cell;
      });
      final before = entry.duck;
      if (lowest == before) continue;
      entry.duck = lowest;
      final goesUp =
          before != null && (lowest == null || lowest!.level > before.level);
      final fade = goesUp ? before.up : lowest!.down;
      entry.verdict = switch (lowest) {
        null => SoundVerdict.goOn(fade: fade),
        SoundCell$Duck(:final level) => SoundVerdict.goOnAtLevel(
          level,
          fade: fade,
        ),
      };
    }
  }

  /// Tells every change since the last time, one participant after another.
  /// One told may change the state again; the outer call goes on until there
  /// is nothing left to tell. [filing] reads its verdict from its handle.
  void _tell(_Entry? filing) {
    if (filing != null) _filing.add(filing);
    if (!_telling) {
      _telling = true;
      try {
        while (_tellOne()) {}
      } finally {
        _telling = false;
      }
    }
    if (filing != null) _filing.remove(filing);
  }

  final Set<_Entry> _filing = {};

  /// Those stopped before they sounded are no longer among [_entries] and
  /// still have to hear it.
  final List<_Entry> _ended = [];

  bool _tellOne() {
    for (final entry in [..._ended, ..._entries, ..._passing]) {
      if (_filing.contains(entry)) continue;
      if (entry.verdict != entry.told ||
          (entry.isPausedAhead && entry.maySound && !entry.isSilent)) {
        entry
          ..told = entry.verdict
          ..isPausedAhead = false;
        _ended.remove(entry);
        _call(() => entry.onVerdict?.call(entry.verdict));
        return true;
      }
      if (entry.output != entry.toldOutput) {
        entry.toldOutput = entry.output;
        _call(() => entry.onOutput?.call(entry.output));
        return true;
      }
    }
    _ended.clear();
    final held = [
      for (final entry in _entries)
        if (entry.wasAdmitted) entry,
    ];
    if (!_sameEntries(held, _toldHolders)) {
      _toldHolders = held;
      _holders = List.unmodifiable([for (final entry in held) entry.claim]);
      _holdersListeners.tell();
      return true;
    }
    final microphone = _entries.any(
      (entry) =>
          entry.claim.needsMicrophone && entry.maySound && !entry.isSilent,
    );
    if (microphone != _toldMicrophone) {
      _toldMicrophone = microphone;
      _microphoneListeners.tell();
      return true;
    }
    if (_tellsReset && !_applying) {
      _tellsReset = false;
      _resetListeners.tell();
      return true;
    }
    return false;
  }

  /// Has one of those told do as it likes: what it throws is its own defect,
  /// and nobody else goes without his word for it.
  static void _call(void Function() callback) {
    try {
      callback();
    } on Object catch (error, stackTrace) {
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }

  /// Whether both hold the same claims; their order does not count.
  static bool _sameEntries(List<_Entry> a, List<_Entry> b) =>
      a.length == b.length && a.every(b.contains);
}

enum _Stage {
  /// Filed again once the claim it waits for leaves.
  queued,

  /// Waits for the displaced to answer, then for the platform.
  pending,

  /// Admitted: a holder, or a passing claim that sounds.
  on,
}

/// One claim and all the arbiter knows of it.
final class _Entry implements SoundHandle {
  _Entry(this._arbiter, this.claim, this.onVerdict, this.onOutput);

  final PolicySoundArbiter _arbiter;

  @override
  final SoundClaim claim;
  final void Function(SoundVerdict verdict)? onVerdict;
  final void Function(SoundOutput output)? onOutput;

  @override
  SoundVerdict verdict = const SoundVerdict.wait();
  SoundVerdict told = const SoundVerdict.wait();

  @override
  SoundOutput output = const SoundOutput.system();
  SoundOutput toldOutput = const SoundOutput.system();

  int? _outputId;

  @override
  int? get outputId => _outputId;

  @override
  set outputId(int? id) {
    if (id == _outputId) return;
    _outputId = id;
    if (!isOver) _arbiter._arm();
  }

  /// Whether the hands paused its output and it has not been told since.
  bool isPausedAhead = false;

  @override
  bool isOver = false;

  _Stage stage = _Stage.pending;

  /// Whether it has ever held.
  bool wasAdmitted = false;

  /// The displaced whose answers it waits for.
  final Set<_Entry> awaits = {};

  /// What others do to it, by who does it: a claim or a lasting event.
  final Map<Object, SoundCell> imposed = {};

  /// Whether a verdict paused it.
  bool isPaused = false;

  /// Whether it is silent of its own accord.
  bool isSilent = false;

  /// Whether it is to sound again as soon as the platform allows.
  bool isResuming = false;

  /// Whether one of its interrupters left it paused for good.
  bool staysPaused = false;

  /// Whether one of its interrupters gives it back paused.
  bool comesBackPaused = false;

  /// Whether the system took the platform's sound from it for good.
  bool lostPlatform = false;

  /// Whether it has yet to answer a pause or a stop.
  bool owesAnswer = false;

  /// The duck its verdict stands at.
  SoundCell$Duck? duck;

  /// Whether nothing keeps it from sounding.
  bool get maySound => !isOver && stage == _Stage.on && !isPaused;

  /// What follows once everything that pauses it has left.
  SoundAfter get after {
    if (staysPaused) return SoundAfter.nothing;
    var after = comesBackPaused
        ? SoundAfter.comesBackPaused
        : SoundAfter.comesBackPlaying;
    for (final cell in imposed.values) {
      if (cell is! SoundCell$Pause) continue;
      if (cell.after.index > after.index) after = cell.after;
    }
    return after;
  }

  /// Whether its verdict lets it sound.
  bool get verdictSounds => switch (verdict) {
    SoundVerdict$GoOn() || SoundVerdict$GoOnAtLevel() => true,
    _ => false,
  };

  /// Whether only the platform stands between it and sounding.
  bool get wantsStart =>
      !isOver &&
      verdict is! SoundVerdict$Stop &&
      ((stage == _Stage.pending && awaits.isEmpty) || isResuming);

  @override
  void answer(SoundAnswer answer) => _arbiter._answer(this, answer);

  @override
  void dispose() => _arbiter._dispose(this);
}

/// Callbacks that may come and go while they are called.
final class _Listeners {
  final List<void Function()> _listeners = [];

  void add(void Function() listener) => _listeners.add(listener);

  void remove(void Function() listener) => _listeners.remove(listener);

  void tell() {
    for (final listener in [..._listeners]) {
      if (_listeners.contains(listener)) PolicySoundArbiter._call(listener);
    }
  }
}

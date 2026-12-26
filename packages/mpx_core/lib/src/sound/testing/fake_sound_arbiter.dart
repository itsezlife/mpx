import 'package:mpx_core/src/sound/sound_arbiter.dart';
import 'package:mpx_core/src/sound/sound_claim.dart';
import 'package:mpx_core/src/sound/sound_output.dart';
import 'package:mpx_core/src/sound/sound_verdict.dart';

/// A [SoundArbiter] without a table or a platform.
///
/// Left alone it lets one claim sound at a time: a new one pauses the holders
/// and goes on once they have answered; passing claims go on at once. A test
/// says otherwise with [refuseNext], with [pausesOthers] and with
/// [FakeSoundHandle.give].
final class FakeSoundArbiter implements SoundArbiter {
  /// Creates a fake arbiter.
  FakeSoundArbiter({this.pausesOthers = true});

  /// Whether a new claim pauses the holders.
  bool pausesOthers;

  /// The reason the next claim is refused with; used up by it.
  SoundRefusal? refuseNext;

  /// Every handle given, oldest first.
  final List<FakeSoundHandle> handles = [];

  /// The handle of the latest claim.
  FakeSoundHandle get last => handles.last;

  final List<FakeSoundHandle> _holding = [];
  final List<void Function()> _holdersListeners = [];
  final List<void Function()> _microphoneListeners = [];
  final List<void Function()> _resetListeners = [];
  bool _microphone = false;
  bool _otherAppPlays = false;

  /// The handles of the claims that hold, the newest last.
  List<FakeSoundHandle> get holding => List.unmodifiable(_holding);

  @override
  FakeSoundHandle file(
    SoundClaim claim, {
    void Function(SoundVerdict verdict)? onVerdict,
    void Function(SoundOutput output)? onOutput,
  }) {
    final handle = FakeSoundHandle._(this, claim, onVerdict, onOutput);
    handles.add(handle);
    if (refuseNext case final reason?) {
      refuseNext = null;
      return handle
        .._verdict = SoundVerdict.refused(reason)
        .._isOver = true;
    }
    if (claim.kind.isPassing) {
      return handle.._verdict = const SoundVerdict.goOn();
    }
    if (pausesOthers) {
      handle._awaits.addAll(_holding.where((holder) => holder._sounds));
      for (final holder in [...handle._awaits]) {
        holder.give(const SoundVerdict.pause());
      }
    }
    if (handle._awaits.isEmpty) {
      handle._verdict = const SoundVerdict.goOn();
      _hold(handle);
    }
    return handle;
  }

  void _hold(FakeSoundHandle handle) {
    if (_holding.contains(handle)) return;
    _holding.add(handle);
    _tellHolders();
  }

  void _drop(FakeSoundHandle handle) {
    if (_holding.remove(handle)) _tellHolders();
  }

  void _tellHolders() {
    _tell(_holdersListeners);
    _checkMicrophone();
  }

  void _checkMicrophone() {
    if (microphoneRecords == _microphone) return;
    _microphone = !_microphone;
    _tell(_microphoneListeners);
  }

  void _answered(FakeSoundHandle answered) {
    for (final handle in [...handles]) {
      if (!handle._awaits.remove(answered) || handle._isOver) continue;
      if (handle._awaits.isEmpty) handle.give(const SoundVerdict.goOn());
    }
    _checkMicrophone();
  }

  static void _tell(List<void Function()> listeners) {
    for (final listener in [...listeners]) {
      if (listeners.contains(listener)) listener();
    }
  }

  /// Says that the platform's sound service was lost and set up again.
  void reset() => _tell(_resetListeners);

  @override
  List<SoundClaim> get holders =>
      List.unmodifiable([for (final handle in _holding) handle.claim]);

  @override
  void addHoldersListener(void Function() listener) =>
      _holdersListeners.add(listener);

  @override
  void removeHoldersListener(void Function() listener) =>
      _holdersListeners.remove(listener);

  @override
  bool get microphoneRecords => _holding.any(
    (handle) =>
        handle.claim.needsMicrophone && handle._sounds && !handle._isSilent,
  );

  @override
  void addMicrophoneListener(void Function() listener) =>
      _microphoneListeners.add(listener);

  @override
  void removeMicrophoneListener(void Function() listener) =>
      _microphoneListeners.remove(listener);

  @override
  bool get otherAppPlays => _otherAppPlays;

  set otherAppPlays(bool value) => _otherAppPlays = value;

  @override
  void addResetListener(void Function() listener) =>
      _resetListeners.add(listener);

  @override
  void removeResetListener(void Function() listener) =>
      _resetListeners.remove(listener);
}

/// A claim filed with a [FakeSoundArbiter], driven by the test.
final class FakeSoundHandle implements SoundHandle {
  FakeSoundHandle._(this._arbiter, this.claim, this._onVerdict, this._onOutput)
    : _output = claim.output;

  final FakeSoundArbiter _arbiter;
  final void Function(SoundVerdict verdict)? _onVerdict;
  final void Function(SoundOutput output)? _onOutput;
  final Set<FakeSoundHandle> _awaits = {};
  SoundVerdict _verdict = const SoundVerdict.wait();
  SoundOutput _output;
  bool _isOver = false;
  bool _isSilent = false;

  /// Every answer given, oldest first.
  final List<SoundAnswer> answers = [];

  @override
  final SoundClaim claim;

  @override
  SoundVerdict get verdict => _verdict;

  @override
  SoundOutput get output => _output;

  @override
  int? outputId;

  @override
  bool get isOver => _isOver;

  bool get _sounds => switch (_verdict) {
    SoundVerdict$GoOn() || SoundVerdict$GoOnAtLevel() => true,
    _ => false,
  };

  /// Gives the claim [verdict], as the arbiter would. Ignored once the claim
  /// is over.
  void give(SoundVerdict verdict) {
    if (_isOver || verdict == _verdict) return;
    _verdict = verdict;
    switch (verdict) {
      case SoundVerdict$Refused():
        _isOver = true;
        _arbiter._drop(this);
      case SoundVerdict$GoOn() || SoundVerdict$GoOnAtLevel():
        _isSilent = false;
        if (!claim.kind.isPassing) _arbiter._hold(this);
      case SoundVerdict$Pause() || SoundVerdict$Stop() || SoundVerdict$Wait():
        break;
    }
    _onVerdict?.call(verdict);
  }

  /// Moves the claim to [output].
  void moveTo(SoundOutput output) {
    if (_isOver || output == _output) return;
    _output = output;
    _onOutput?.call(output);
  }

  @override
  void answer(SoundAnswer answer) {
    if (_isOver) return;
    answers.add(answer);
    if (answer == SoundAnswer.refused && _sounds) {
      give(const SoundVerdict.refused(SoundRefusal.activationFailed));
      _arbiter._answered(this);
      return;
    }
    _isSilent = answer != SoundAnswer.done;
    if (_verdict is SoundVerdict$Stop) _end();
    _arbiter._answered(this);
  }

  @override
  void dispose() {
    if (_isOver) return;
    _end();
    _arbiter._answered(this);
  }

  void _end() {
    _isOver = true;
    _arbiter._drop(this);
  }
}

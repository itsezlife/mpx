import 'dart:async';

import 'package:mpx_core/src/sound/ear/ear_sensors.dart';
import 'package:mpx_core/src/sound/ear/raise_detector.dart';
import 'package:mpx_core/src/sound/ear/raise_motion.dart';
import 'package:mpx_core/src/sound/ear/raise_policy.dart';

/// The [RaiseDetector] that follows a [RaisePolicy] over [EarSensors].
///
/// One reading is taken in at a time: first what it says of the phone, then
/// what follows from it, then which sensors are still worth reading.
final class PolicyRaiseDetector implements RaiseDetector {
  /// Creates a detector over [sensors], which it owns. [clock] tells the time
  /// that passes.
  PolicyRaiseDetector({
    required EarSensors sensors,
    this.policy = const RaisePolicy(),
    Duration Function()? clock,
  }) : _sensors = sensors,
       _clock = clock ?? _stopwatch() {
    if (!policy.isOn) return;
    _samples = sensors.samples.listen(_read);
    unawaited(_learn());
  }

  static Duration Function() _stopwatch() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  /// How a raise is told.
  final RaisePolicy policy;

  final EarSensors _sensors;
  final Duration Function() _clock;
  StreamSubscription<EarSample>? _samples;
  EarAbilities _has = EarAbilities.none;

  final List<void Function()> _listeners = [];
  final List<RaiseSurface> _surfaces = [];
  RaiseUse _use = RaiseUse.none;
  EarSense _sense = EarSense.nothing;
  bool _isDisposed = false;

  late RaiseMotion _motion = RaiseMotion(policy.motion);
  Duration _at = Duration.zero;
  double? _firstDistance;
  bool _believesDistance = false;
  bool _isNear = false;
  bool _isAtEar = false;

  /// The surface that was told of the raise the phone is still in.
  RaiseSurface? _told;

  /// Whether this stay at the ear may start nothing more.
  bool _isSpent = false;

  /// When what is listened to began and when the last of it ended.
  Duration _listensFrom = Duration.zero;
  Duration? _listenedUntil;

  @override
  bool get isAtEar => _isAtEar;

  @override
  void addEarListener(void Function() listener) => _listeners.add(listener);

  @override
  void removeEarListener(void Function() listener) =>
      _listeners.remove(listener);

  Future<void> _learn() async {
    _has = await _sensors.abilities;
    _follow();
  }

  // --- What it is for ---

  @override
  void use(RaiseUse use) {
    if (_isDisposed || use == _use) return;
    final before = _use;
    _use = use;
    if (use == RaiseUse.listen) _listensFrom = _clock();
    if (before == RaiseUse.listen) {
      final now = _listenedUntil = _clock();
      if (now - _listensFrom >= policy.startsAgainAfter) _isSpent = false;
    }
    _follow();
  }

  @override
  void enter(RaiseSurface surface) {
    if (_isDisposed) return;
    _surfaces
      ..remove(surface)
      ..add(surface);
    _follow();
  }

  @override
  void leave(RaiseSurface surface) {
    if (_isDisposed || !_surfaces.remove(surface)) return;
    if (identical(surface, _told)) _endTold();
    _follow();
  }

  /// After a change that no reading brought.
  void _follow() {
    if (_isDisposed) return;
    // What plays stays where it is heard while nobody looks; with nothing to
    // hear there is no ear to be at.
    final isIdle = _use == RaiseUse.none || _use == RaiseUse.start;
    if (isIdle && !_isUseful) _setAtEar(false);
    if (_isUseful && _sense.near) _decide();
    _senseWhatCounts();
  }

  /// Whether the phone at the ear could do anything now.
  bool get _isUseful {
    if (!policy.isOn || !_has.near) return false;
    return switch (_use) {
      RaiseUse.none => false,
      RaiseUse.start => _surfaces.isNotEmpty && _has.motion,
      RaiseUse.listen ||
      RaiseUse.record => _surfaces.isNotEmpty || policy.listensAnywhere,
    };
  }

  bool get _needsRaise =>
      _use == RaiseUse.start || (policy.listeningNeedsRaise && _has.motion);

  // --- Readings ---

  void _read(EarSample sample) {
    if (_isDisposed) return;
    _at = sample.at;
    switch (sample) {
      case EarSample$Distance():
        // One read before it was switched off comes late.
        if (_sense.near) _isNear = _readDistance(sample);
        _motion.read(sample, isNear: _isNear);
      case EarSample$Gravity() ||
          EarSample$Movement() ||
          EarSample$Acceleration():
        _motion.read(sample, isNear: _isNear);
    }
    if (_isUseful) _decide();
    if (_isDisposed) return;
    _motion.expire(_at);
    _senseWhatCounts();
  }

  bool _readDistance(EarSample$Distance sample) {
    final EarSample$Distance(:distance, :maximum) = sample;
    final first = _firstDistance ??= distance;
    _believesDistance |= !policy.needsTwoDistances || distance != first;
    return _believesDistance &&
        distance < policy.nearUnder &&
        distance != maximum;
  }

  bool get _isRaised => _isAtEar || !_needsRaise || _motion.isRaised(_at);

  bool get _mayGo =>
      _use != RaiseUse.start || _isAtEar || _surfaces.last.mayStart();

  void _decide() {
    if (!_isNear) {
      if (_sense.near) _setAtEar(false);
      return;
    }
    if (!_isRaised || !_mayGo) return;
    _setAtEar(true);
    _motion.use();
    _start();
  }

  void _start() {
    if (_use != RaiseUse.start || _isSpent || _surfaces.isEmpty) return;
    final surface = _surfaces.last;
    if (!surface.mayStart()) return;
    _isSpent = true;
    _told = surface;
    final since = switch (_listenedUntil) {
      final until? => _clock() - until,
      null => policy.recordsAfterListening,
    };
    final left = policy.recordsAfterListening - since;
    surface.onRaised(left.isNegative ? Duration.zero : left);
  }

  void _setAtEar(bool isAtEar) {
    if (isAtEar == _isAtEar) return;
    _isAtEar = isAtEar;
    _isSpent = false;
    for (final listener in [..._listeners]) {
      if (_listeners.contains(listener)) listener();
    }
    if (!isAtEar) _endTold();
  }

  void _endTold() {
    final told = _told;
    _told = null;
    told?.onLowered?.call();
  }

  // --- What is worth reading ---

  void _senseWhatCounts() {
    if (_isDisposed) return;
    final sense = _isUseful ? _senseOfNow() : EarSense.nothing;
    if (sense == _sense) return;
    if (!sense.near) {
      _isNear = false;
      _firstDistance = null;
      _believesDistance = false;
    }
    if (sense.motionEvery == null) _motion = RaiseMotion(policy.motion);
    _sense = sense;
    _sensors.sense(sense);
  }

  EarSense _senseOfNow() {
    final waitsForRaise = _use == RaiseUse.start && policy.nearOnlyOnceRaised;
    return EarSense(
      near: !waitsForRaise || _isRaised,
      motionEvery: _needsRaise ? policy.motionEvery : null,
      // Known to be raised, not only taken for it.
      turnsScreenOff:
          policy.turnsScreenOff &&
          (_isAtEar || (_needsRaise && _isRaised && _mayGo)),
    );
  }

  @override
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    _listeners.clear();
    _surfaces.clear();
    _isAtEar = false;
    final samples = _samples?.cancel();
    final sensors = _sensors.dispose();
    await samples;
    await sensors;
  }
}

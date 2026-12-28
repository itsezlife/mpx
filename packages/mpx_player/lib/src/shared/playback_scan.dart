import 'dart:async';

import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/playback_queue_policy.dart';
import 'package:mpx_player/src/shared/shared_player.dart';

/// A press on "next" or "previous" that may become a run through the item: it
/// scans once it was held for as long as its [PlaybackScanRule] says, faster
/// and faster, until [end].
///
/// Forward the item sounds at the speeds of the rule, back it is silent. An
/// item that pauses or leaves its slot is not scanned on.
final class PlaybackScan {
  /// Creates a scan of [_slot]'s item, as the press starts.
  PlaybackScan(this._slot, this._rule, {required this.isForward})
    : _item = _slot.state.value.item?.key {
    _timer = Timer(_rule.after, _start);
  }

  final PlaybackSlot _slot;
  final PlaybackScanRule _rule;
  final PlaybackItemKey? _item;
  late Timer _timer;

  /// Whether the position is this one's to move.
  bool _runs = false;

  // Where the way back is.
  Duration _at = Duration.zero;

  /// Which way it runs.
  final bool isForward;

  /// Whether the press was long enough to be one.
  bool get hasStarted => _hasStarted;
  bool _hasStarted = false;

  bool get _hasItem {
    final state = _slot.state.value;
    return state.isOn && state.item?.key == _item;
  }

  void _start() {
    _hasStarted = true;
    if (!_hasItem) return;
    _runs = true;
    if (isForward) {
      _slot.scan(_rule.forward.first);
      _timer = Timer.periodic(_rule.stepsEvery, _faster);
    } else {
      _at = _slot.position;
      _slot.holdPosition(pauses: true);
      _timer = Timer.periodic(_rule.seeksEvery, _back);
    }
  }

  void _faster(Timer timer) {
    if (!_hasItem) return _stop();
    _slot.scan(_speed(_rule.forward, timer.tick));
  }

  void _back(Timer timer) {
    if (!_hasItem) return _stop();
    final run = _rule.seeksEvery * (timer.tick - 1);
    final steps = run.inMicroseconds ~/ _rule.stepsEvery.inMicroseconds;
    _at -= _rule.seeksEvery * _speed(_rule.back, steps);
    if (_at.isNegative) _at = Duration.zero;
    _slot.seekTo(_at);
  }

  static double _speed(List<double> speeds, int step) =>
      speeds[step < speeds.length ? step : speeds.length - 1];

  /// The press is over: the item plays on as before. False when it was a tap,
  /// which is the caller's.
  bool end() {
    _stop();
    return _hasStarted;
  }

  void _stop() {
    _timer.cancel();
    if (!_runs) return;
    _runs = false;
    isForward ? _slot.scan(null) : _slot.releasePosition();
  }
}

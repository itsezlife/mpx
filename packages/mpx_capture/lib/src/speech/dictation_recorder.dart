import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_capture/src/job/capture_job.dart';
import 'package:mpx_capture/src/voice/pcm_capture_hand.dart';
import 'package:mpx_capture/src/voice/voice_level_meter.dart';
import 'package:mpx_capture/src/voice/voice_record_policy.dart';
import 'package:mpx_capture/src/voice/voice_shaping.dart';
import 'package:mpx_core/mpx_core.dart';

/// What a `CaptureRecordSession` listens with for a dictation: a microphone
/// whose sound goes to the host's recogniser, and into no file.
final class DictationRecorder {
  /// Binds the parts.
  ///
  /// [readClaim] is what a dictation files with [arbiter] at each opening, from
  /// the host's sound policy: [SoundArbitrationPolicy.dictation]. Null files
  /// nothing, and so pauses nothing. [readInput] names the microphone, as for
  /// a voice. [policy] is the voice recorder's: it scales the level.
  const DictationRecorder({
    required PcmCaptureHand hand,
    required SoundArbiter arbiter,
    required SoundKind? Function() readClaim,
    required VoiceRecordPolicy policy,
    SoundInput Function() readInput = _systemInput,
  }) : _hand = hand,
       _arbiter = arbiter,
       _readClaim = readClaim,
       _policy = policy,
       _readInput = readInput;

  static SoundInput _systemInput() => const SoundInput.system();

  final PcmCaptureHand _hand;
  final SoundArbiter _arbiter;
  final SoundKind? Function() _readClaim;
  final VoiceRecordPolicy _policy;
  final SoundInput Function() _readInput;

  /// The sound of one dictation, not open yet; [onSound] gets it.
  @internal
  DictationSource create(void Function(Float32List block) onSound) =>
      DictationSource._(this, onSound);
}

/// The microphone of one dictation. It tells of a change of [elapsed], [level]
/// and [isLost].
@internal
final class DictationSource extends ChangeNotifier {
  DictationSource._(this._owner, this._onSound)
    : _meter = VoiceLevelMeter(_owner._policy);

  final DictationRecorder _owner;
  final void Function(Float32List block) _onSound;
  final VoiceLevelMeter _meter;
  _Microphone? _microphone;
  int _samples = 0;

  /// How much was heard.
  Duration get elapsed => VoiceShaping.durationOf(_samples);

  /// How loud it is, 0 to 1.
  double level = 0;

  /// Whether the sound or the microphone was taken away.
  bool isLost = false;

  /// Completes once the microphone and the sound are given back.
  Future<void> freed = Future<void>.value();

  /// Opens the microphone once [after] is over. Fails with a
  /// [CaptureException]; [CaptureCancelled] when [close] took it back.
  Future<void> open({Future<void>? after}) async {
    if (_microphone != null) return;
    isLost = false;
    final microphone = _microphone = _Microphone(this);
    final before = freed;
    try {
      await microphone.open([before, ?after]);
    } on Object {
      if (identical(_microphone, microphone)) unawaited(close());
      rethrow;
    }
  }

  /// Closes the microphone; [open] opens it again. What was heard before comes
  /// first.
  Future<void> close() {
    final microphone = _microphone;
    if (microphone == null) return freed;
    _microphone = null;
    level = 0;
    _meter.reset();
    return freed = microphone.close();
  }

  void _hear(_Microphone from, Float32List block) {
    if (block.isEmpty) return;
    _samples += block.length;
    _onSound(block);
    if (!identical(from, _microphone)) return;
    level = _meter.add(block) ?? level;
    notifyListeners();
  }

  void _lose(_Microphone from) {
    if (!identical(from, _microphone)) return;
    unawaited(close());
    isLost = true;
    notifyListeners();
  }
}

/// One opening of the microphone, from its claim to its end.
final class _Microphone {
  _Microphone(this._source) {
    _granted.future.ignore();
  }

  final DictationSource _source;
  final Completer<void> _granted = Completer<void>();
  final Completer<void> _heard = Completer<void>();
  final Completer<void> _ending = Completer<void>();
  SoundHandle? _handle;
  PcmFeed? _feed;
  Future<void> _work = Future<void>.value();

  /// Why it does not open, once it does not.
  CaptureException? _taken;

  bool get _isOver => _ending.isCompleted;

  Future<void> open(List<Future<void>> after) => _work = _open(after);

  Future<void> _open(List<Future<void>> after) async {
    final owner = _source._owner;
    if (owner._readClaim() case final kind?) {
      final handle = _handle = owner._arbiter.file(
        SoundClaim(kind),
        onVerdict: _onVerdict,
      );
      _onVerdict(handle.verdict);
    } else {
      _granted.complete();
    }
    await _granted.future;
    await Future.any([Future.wait(after), _ending.future]);
    _check();
    final feed = _feed = await owner._hand.open(input: owner._readInput());
    _check();
    feed.blocks.listen(
      (block) => _source._hear(this, block),
      onError: (Object _) => _source._lose(this),
      onDone: () {
        _heard.complete();
        _source._lose(this);
      },
    );
  }

  void _check() {
    if (_taken case final error?) throw error;
    if (_isOver) throw const CaptureCancelled();
  }

  void _onVerdict(SoundVerdict verdict) {
    switch (verdict) {
      case SoundVerdict$GoOn(playing: true) || SoundVerdict$GoOnAtLevel():
        if (!_granted.isCompleted) _granted.complete();
      case SoundVerdict$Refused(:final reason):
        _take(CaptureRefused(reason));
      case SoundVerdict$Pause() ||
          SoundVerdict$Stop() ||
          SoundVerdict$GoOn(playing: false):
        _take(
          const CaptureFailed(
            'the sound was taken',
            code: CaptureFailed.interrupted,
          ),
        );
      case SoundVerdict$Wait():
        break;
    }
  }

  void _take(CaptureException error) {
    if (_isOver) return;
    _taken ??= error;
    if (!_granted.isCompleted) _granted.completeError(error);
    // One that is still opening fails there.
    if (_feed != null) _source._lose(this);
  }

  /// Closes the microphone and gives the claim up, in this order: who waits
  /// for the sound gets it when the device is free.
  Future<void> close() async {
    _ending.complete();
    if (!_granted.isCompleted) _granted.completeError(const CaptureCancelled());
    var isOpen = true;
    try {
      await _work;
    } on Object {
      isOpen = false;
    }
    try {
      await _feed?.close();
      if (isOpen) await _heard.future;
    } on Object {
      // It is as closed as it gets.
    } finally {
      _handle
        ?..answer(SoundAnswer.done)
        ..dispose();
    }
  }
}

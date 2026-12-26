import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_capture/src/job/capture_job.dart';
import 'package:mpx_capture/src/voice/pcm_capture_hand.dart';
import 'package:mpx_capture/src/voice/pcm_processor.dart';
import 'package:mpx_capture/src/voice/voice_file.dart';
import 'package:mpx_capture/src/voice/voice_file_io.dart'
    if (dart.library.js_interop) 'package:mpx_capture/src/voice/voice_file_web.dart'
    as files;
import 'package:mpx_capture/src/voice/voice_level_meter.dart';
import 'package:mpx_capture/src/voice/voice_record_policy.dart';
import 'package:mpx_capture/src/voice/voice_recorder.dart';
import 'package:mpx_capture/src/voice/voice_shaping.dart';
import 'package:mpx_core/mpx_core.dart';

/// The [VoiceRecorder] of every platform: the sound of a [PcmCaptureHand],
/// through an [OggOpusCodec], into a file.
///
/// It never touches the platform's sound: it files its claim with the
/// [SoundArbiter] and does what the verdict says. A pause gives the claim up,
/// a resume files it again; a verdict that takes the sound pauses the
/// recording ([VoicePause.soundLost]) and loses nothing of it.
final class CodecVoiceRecorder implements VoiceRecorder {
  /// Creates a recorder.
  ///
  /// [readInput] names the microphone at each opening, from the host's
  /// settings: [SoundRoutePolicy.inputOf] of its sound policy.
  /// [createProcessor] makes the processor of one recording.
  CodecVoiceRecorder({
    required PcmCaptureHand hand,
    required OggOpusCodec codec,
    required SoundArbiter arbiter,
    required VoiceRecordPolicy policy,
    SoundInput Function() readInput = _systemInput,
    PcmProcessor? Function()? createProcessor,
    Timer Function(Duration delay, void Function() callback) startTimer =
        Timer.new,
  }) : _hand = hand,
       _codec = codec,
       _arbiter = arbiter,
       _policy = policy,
       _readInput = readInput,
       _createProcessor = createProcessor,
       _startTimer = startTimer;

  static SoundInput _systemInput() => const SoundInput.system();

  final PcmCaptureHand _hand;
  final OggOpusCodec _codec;
  final SoundArbiter _arbiter;
  final VoiceRecordPolicy _policy;
  final SoundInput Function() _readInput;
  final PcmProcessor? Function()? _createProcessor;
  final Timer Function(Duration, void Function()) _startTimer;

  /// The recording before, whose microphone has to be free first.
  _Recording? _last;

  @override
  Future<MicrophonePermission> access() => _hand.access();

  @override
  Future<bool> requestPermission() async =>
      await _hand.requestAccess() == MicrophonePermission.granted;

  @override
  Future<List<MicrophoneDevice>> devices() => _hand.devices();

  @override
  VoiceRecording start({
    required String outputPath,
    SoundClaim claim = const SoundClaim(SoundKind.voiceRecording),
    RecordedTake? onto,
    Future<void> Function()? opensAfter,
    void Function(Float32List samples)? onSound,
  }) {
    assert(onto?.path != outputPath, 'A take is not recorded into itself.');
    final before = _last?._released;
    return _last = _Recording(this, claim, onto, onSound)
      .._start(outputPath, before: before, opensAfter: opensAfter);
  }

  @override
  Future<VoiceOutput> cut(
    RecordedTake take, {
    required String outputPath,
  }) async {
    VoiceFile? file;
    try {
      final bytes = await _keptPart(take);
      final made = file = await files.$createVoiceFile(outputPath);
      await made.add(bytes);
      final builder = AudioWaveformBuilder();
      final length = await _read(bytes, builder);
      final (:path, :size) = await made.finish();
      return VoiceOutput(
        path: path,
        size: size,
        duration: VoiceShaping.durationOf(length),
        waveform: builder.waveform,
      );
    } on Object catch (error, stackTrace) {
      await file?.delete();
      Error.throwWithStackTrace(_Recording._typed(error), stackTrace);
    }
  }

  @override
  Future<void> delete(String path) => files.$deleteVoiceFile(path);

  /// The bytes of what [take] keeps.
  Future<Uint8List> _keptPart(RecordedTake take) async {
    final whole = await files.$readVoiceFile(take.path);
    return switch (take.trim) {
      RecordTrim(:final start, :final end) => _codec.crop(
        whole,
        start: VoiceShaping.samplesIn(start),
        end: VoiceShaping.samplesIn(end),
      ),
      null => whole,
    };
  }

  /// Adds the sound of [file] to [builder]; its length in samples.
  Future<int> _read(
    Uint8List file,
    AudioWaveformBuilder builder, {
    bool Function() goesOn = _always,
  }) async {
    final decoder = await _codec.openDecoder(file);
    try {
      while (goesOn()) {
        final samples = await decoder.read(OggOpusCodec.sampleRate);
        if (samples.isEmpty) break;
        builder.add(samples);
      }
      return decoder.length;
    } finally {
      await decoder.close();
    }
  }

  static bool _always() => true;
}

final class _Recording implements VoiceRecording {
  _Recording(this._owner, this._claim, this._onto, this._onSound)
    : _shaping = VoiceShaping(_owner._policy, hasBeginning: _onto == null),
      _meter = VoiceLevelMeter(_owner._policy),
      _processor = _owner._createProcessor?.call(),
      _before = _onto?.keptDuration ?? Duration.zero {
    _output.future.ignore();
    _started.future.ignore();
    _state.value = VoiceRecordingState(elapsed: _before);
  }

  final CodecVoiceRecorder _owner;
  final SoundClaim _claim;
  final RecordedTake? _onto;
  final void Function(Float32List samples)? _onSound;
  final VoiceShaping _shaping;
  final VoiceLevelMeter _meter;
  PcmProcessor? _processor;

  final Completer<void> _started = Completer<void>();
  final Completer<VoiceOutput> _output = Completer<VoiceOutput>();
  final ValueNotifier<VoiceRecordingState> _state =
      ValueNotifier<VoiceRecordingState>(const VoiceRecordingState());

  /// The length of the take recorded onto, and the samples since.
  final Duration _before;
  int _samples = 0;

  final AudioWaveformBuilder _builder = AudioWaveformBuilder();

  /// The sound since, while the take recorded onto is still being read for its
  /// waveform; null once it is.
  List<Float32List>? _unread;
  Future<void> _reading = Future<void>.value();

  /// What is written, in order.
  Future<void> _writing = Future<void>.value();
  VoiceFile? _file;
  OggOpusEncoder? _encoder;
  Uint8List? _prefix;

  /// The opening under way or the microphone that is open.
  _Opening? _opening;

  /// Completes when a dropped recording left nothing behind.
  Future<void> _cleared = Future<void>.value();

  /// Completes when the microphone of the last opening is free.
  Future<void> _released = Future<void>.value();

  VoiceRecordingPhase get _phase => _state.value.phase;

  bool get _isDone => _phase == VoiceRecordingPhase.done;

  @override
  Future<void> get started => _started.future;

  @override
  ValueListenable<VoiceRecordingState> get state => _state;

  @override
  Future<VoiceOutput> get output => _output.future;

  @override
  AudioWaveform get waveform => _unread == null
      ? _builder.waveform
      : AudioWaveform(_onto?.waveform ?? const []);

  // --- Start ---

  void _start(
    String path, {
    required Future<void>? before,
    required Future<void> Function()? opensAfter,
  }) {
    if (_onto != null) _unread = [];
    unawaited(() async {
      try {
        await before;
        if (_isDone) return;
        final access = await _owner._hand.access();
        if (_isDone) return;
        if (access != MicrophonePermission.granted) {
          throw const CapturePermissionDenied('no access to the microphone');
        }
        final opening = _open(
          delays: true,
          opensAfter: opensAfter,
          prepare: () => _prepare(path),
        );
        await opening.done;
        if (_isDone) return;
        _started.complete();
        _goOn(opening);
      } on Object catch (error, stackTrace) {
        await _fail(error, stackTrace);
      }
    }());
  }

  /// Makes the file and the encoder ready, and reads the take recorded onto.
  Future<void> _prepare(String path) async {
    if (_onto case final onto?) _prefix = await _owner._keptPart(onto);
    final encoder = await _owner._codec.startEncoder(_owner._policy.encoder);
    if (_isDone) return encoder.close();
    _encoder = encoder;
    final file = await files.$createVoiceFile(path);
    if (_isDone) return file.delete();
    _file = file;
    if (_prefix case final prefix?) _reading = _readWaveform(prefix);
  }

  /// Puts the take recorded onto before the sound since.
  Future<void> _readWaveform(Uint8List prefix) async {
    try {
      await _owner._read(prefix, _builder, goesOn: () => !_isDone);
      _unread?.forEach(_builder.add);
      _unread = null;
    } on Object catch (error, stackTrace) {
      // Not awaited: it waits for what is written, and that for this.
      unawaited(_fail(error, stackTrace));
    }
  }

  _Opening _open({
    required bool delays,
    Future<void> Function()? opensAfter,
    Future<void> Function()? prepare,
  }) =>
      _opening = _Opening(this)
        .._begin(delays: delays, opensAfter: opensAfter, prepare: prepare);

  // --- Sound ---

  void _take(Float32List block) {
    if (_isDone || block.isEmpty) return;
    final sound = _process((processor) => processor.process(block)) ?? block;
    _record(sound);
    final level = _meter.add(sound);
    if (_phase != VoiceRecordingPhase.recording) return;
    // The time moves with every block, the level once a window is full.
    _emit(VoiceRecordingPhase.recording, level: level ?? _state.value.level);
  }

  /// What the processor makes of its sound; null without one, or when it broke
  /// down and is dropped.
  Float32List? _process(Float32List Function(PcmProcessor processor) work) {
    final processor = _processor;
    if (processor == null) return null;
    try {
      return work(processor);
    } on Object {
      _processor = null;
      return null;
    }
  }

  void _record(Float32List sound) {
    _samples += sound.length;
    _encode(_shaping.add(sound));
  }

  void _encode(Float32List samples) {
    if (samples.isEmpty) return;
    _onSound?.call(samples);
    if (_unread case final unread?) {
      unread.add(samples);
    } else {
      _builder.add(samples);
    }
    _write((encoder, file) async => file.add(await encoder.add(samples)));
  }

  void _write(
    Future<void> Function(OggOpusEncoder encoder, VoiceFile file) work,
  ) {
    _writing = _writing.then((_) async {
      if (_isDone) return;
      try {
        await work(_encoder!, _file!);
      } on Object catch (error, stackTrace) {
        // Not awaited: it waits for this.
        unawaited(_fail(error, stackTrace));
      }
    });
  }

  // --- Controls ---

  @override
  Future<void> pause() => _pause(VoicePause.asked);

  Future<void> _pause(VoicePause cause) async {
    switch (_phase) {
      case VoiceRecordingPhase.recording:
        _emit(VoiceRecordingPhase.paused, pause: cause);
        await _release();
        _meter.reset();
        // What the microphone still had to give came after the pause.
        if (_phase == VoiceRecordingPhase.paused) {
          _emit(VoiceRecordingPhase.paused, pause: cause);
        }
        _write((encoder, file) async => file.add(await encoder.flush()));
        return _writing;
      case VoiceRecordingPhase.paused:
        await _release();
      case VoiceRecordingPhase.starting:
      case VoiceRecordingPhase.finishing:
      case VoiceRecordingPhase.done:
        break;
    }
  }

  @override
  Future<void> resume() async {
    if (_phase != VoiceRecordingPhase.paused) return;
    if (_opening case final under?) return under.done;
    await _released;
    if (_phase != VoiceRecordingPhase.paused) throw const CaptureCancelled();
    if (_opening case final under?) return under.done;
    final opening = _open(delays: false);
    try {
      await opening.done;
    } on Object catch (error, stackTrace) {
      if (identical(_opening, opening)) await _release();
      Error.throwWithStackTrace(_typed(error), stackTrace);
    }
    if (identical(_opening, opening)) _goOn(opening);
  }

  void _goOn(_Opening opening) {
    _emit(VoiceRecordingPhase.recording);
    opening._listen();
    if (opening._loss case final cause?) unawaited(_pause(cause));
  }

  @override
  Future<VoiceOutput> stop() {
    switch (_phase) {
      case VoiceRecordingPhase.starting:
        unawaited(cancel());
      case VoiceRecordingPhase.recording:
      case VoiceRecordingPhase.paused:
        _emit(VoiceRecordingPhase.finishing);
        unawaited(_finish());
      case VoiceRecordingPhase.finishing:
      case VoiceRecordingPhase.done:
        break;
    }
    return output;
  }

  Future<void> _finish() async {
    await _release();
    if (_process((processor) => processor.finish()) case final rest?) {
      _record(rest);
    }
    _encode(_shaping.finish());
    _write((encoder, file) async {
      await file.add(await encoder.finish());
      await _reading;
      var duration = _elapsed;
      if (_prefix case final prefix?) {
        final codec = _owner._codec;
        final whole = _samples == 0
            ? prefix
            : await codec.join([prefix, await file.read()]);
        await file.replace(whole);
        final decoder = await codec.openDecoder(whole);
        duration = VoiceShaping.durationOf(decoder.length);
        await decoder.close();
      }
      if (_isDone) return;
      final (:path, :size) = await file.finish();
      if (_isDone) return file.delete();
      _emit(VoiceRecordingPhase.done);
      _output.complete(
        VoiceOutput(
          path: path,
          size: size,
          duration: duration,
          waveform: _builder.waveform,
        ),
      );
    });
  }

  @override
  Future<void> cancel() => _fail(const CaptureCancelled(), StackTrace.current);

  Future<void> _fail(Object error, StackTrace stackTrace) {
    if (_isDone) return _cleared;
    final failure = _typed(error);
    _emit(VoiceRecordingPhase.done);
    if (!_started.isCompleted) _started.completeError(failure, stackTrace);
    _output.completeError(failure, stackTrace);
    return _cleared = _clear();
  }

  Future<void> _clear() async {
    await _release();
    await _writing;
    await _encoder?.close();
    await _file?.delete();
  }

  static CaptureException _typed(Object error) => switch (error) {
    final CaptureException error => error,
    OggOpusFailed(:final code) => CaptureFailed('$error', code: code),
    _ => CaptureFailed('$error'),
  };

  // --- Microphone ---

  /// Closes the microphone, or takes its opening back, and gives the claim up.
  Future<void> _release() {
    final opening = _opening;
    if (opening == null) return _released;
    _opening = null;
    return _released = opening._end();
  }

  Duration get _elapsed => _before + VoiceShaping.durationOf(_samples);

  void _emit(VoiceRecordingPhase phase, {double? level, VoicePause? pause}) {
    if (_isDone) return;
    _state.value = VoiceRecordingState(
      phase: phase,
      elapsed: _elapsed,
      level: level ?? 0,
      pause: pause,
    );
  }
}

/// One opening of the microphone, from its claim to its end.
final class _Opening {
  _Opening(this._recording);

  final _Recording _recording;
  final Completer<void> _done = Completer<void>();
  final Completer<void> _granted = Completer<void>();
  final Completer<void> _heard = Completer<void>();
  SoundHandle? _handle;
  PcmFeed? _feed;
  Timer? _delay;
  Future<void>? _work;
  bool _isOver = false;
  bool _listens = false;

  /// What took the microphone, once something did.
  VoicePause? _loss;

  CodecVoiceRecorder get _owner => _recording._owner;

  /// Completes once the microphone is open.
  Future<void> get done => _done.future;

  final Completer<void> _ending = Completer<void>();

  void _begin({
    required bool delays,
    required Future<void> Function()? opensAfter,
    required Future<void> Function()? prepare,
  }) {
    _done.future.ignore();
    _granted.future.ignore();
    final policy = _owner._policy;
    final delay = !delays
        ? Duration.zero
        : _owner._arbiter.holders.isEmpty
        ? policy.startDelay
        : policy.startDelayAfterSound ?? policy.startDelay;
    final handle = _handle = _owner._arbiter.file(
      _recording._claim,
      onVerdict: _onVerdict,
    );
    _onVerdict(handle.verdict);
    _work = _run(delay, opensAfter, prepare);
  }

  Future<void> _run(
    Duration delay,
    Future<void> Function()? opensAfter,
    Future<void> Function()? prepare,
  ) async {
    try {
      final waited = _wait(delay);
      await _granted.future;
      await prepare?.call();
      await waited;
      await Future.any([
        opensAfter?.call() ?? Future<void>.value(),
        _ending.future,
      ]);
      if (_isOver) return;
      _feed = await _owner._hand.open(input: _owner._readInput());
      if (!_done.isCompleted) _done.complete();
    } on Object catch (error, stackTrace) {
      if (!_done.isCompleted) _done.completeError(error, stackTrace);
    }
  }

  Future<void> _wait(Duration delay) {
    if (delay == Duration.zero) return Future<void>.value();
    final over = Completer<void>();
    _delay = _owner._startTimer(delay, over.complete);
    return Future.any([over.future, _ending.future]);
  }

  /// Lets the sound into the recording.
  void _listen() {
    _listens = true;
    _feed?.blocks.listen(
      _recording._take,
      onError: (Object _) => _lose(VoicePause.deviceLost),
      onDone: () {
        if (!_heard.isCompleted) _heard.complete();
        if (!_isOver) _lose(VoicePause.deviceLost);
      },
    );
  }

  void _onVerdict(SoundVerdict verdict) {
    switch (verdict) {
      case SoundVerdict$GoOn(playing: true) || SoundVerdict$GoOnAtLevel():
        if (!_granted.isCompleted) _granted.complete();
      case SoundVerdict$Refused(:final reason):
        _interrupt(CaptureRefused(reason));
      case SoundVerdict$Pause() ||
          SoundVerdict$Stop() ||
          SoundVerdict$GoOn(playing: false):
        _interrupt(
          const CaptureFailed(
            'the sound was taken',
            code: CaptureFailed.interrupted,
          ),
        );
      case SoundVerdict$Wait():
        break;
    }
  }

  void _interrupt(CaptureException error) {
    if (_isOver) return;
    if (!_done.isCompleted) _done.completeError(error, StackTrace.current);
    if (!_granted.isCompleted) _granted.completeError(error);
    _lose(VoicePause.soundLost);
  }

  /// Pauses the recording this microphone serves.
  void _lose(VoicePause cause) {
    if (_isOver) return;
    _loss = cause;
    unawaited(_recording._pause(cause));
  }

  /// Closes the microphone and gives the claim up, in this order: who waits
  /// for the sound gets it when the device is free.
  Future<void> _end() async {
    _isOver = true;
    _delay?.cancel();
    _ending.complete();
    if (!_done.isCompleted) {
      _done.completeError(const CaptureCancelled(), StackTrace.current);
    }
    if (!_granted.isCompleted) _granted.completeError(const CaptureCancelled());
    try {
      await _work;
      if (_feed case final feed?) {
        await feed.close();
        if (_listens) await _heard.future;
      }
    } finally {
      _handle
        ?..answer(SoundAnswer.done)
        ..dispose();
    }
  }
}

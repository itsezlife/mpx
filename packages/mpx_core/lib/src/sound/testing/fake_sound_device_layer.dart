import 'dart:async';
import 'dart:typed_data';

import 'package:mpx_core/src/audio/sample_time.dart';
import 'package:mpx_core/src/sound/device/sound_device_layer.dart';

/// A [SoundDeviceLayer] of devices a test plugs in and out. What is played
/// takes its own time; what is attached sounds until it is stopped. It reads
/// WAV files of 16-bit samples at the layer's rate with a plain head.
final class FakeSoundDeviceLayer implements SoundDeviceLayer {
  /// Creates a layer with one output and one input.
  FakeSoundDeviceLayer({
    this.closesAfter = SoundDeviceLayer.defaultClosesAfter,
  });

  @override
  final Duration closesAfter;

  /// The outputs that are there. With none, no output opens.
  List<SoundDevice> outputs = [
    const SoundDevice(id: 'speakers', name: 'Speakers', isDefault: true),
  ];

  /// The inputs that are there. With none, no input opens.
  List<SoundDevice> inputs = [
    const SoundDevice(id: 'microphone', name: 'Microphone', isDefault: true),
  ];

  /// How many of the next opens fail.
  int refusals = 0;

  /// The gain of every source added with [play], in order.
  final List<double> played = [];

  /// The device of every output opened, in order.
  final List<String> openedOutputs = [];

  /// The device of every input opened, in order.
  final List<String> openedInputs = [];

  final StreamController<SoundDeviceEvent> _events =
      StreamController.broadcast();
  final List<_FakeSource> _sources = [];
  _FakeRecording? _recording;
  String? _outputId;
  String? _inputId;
  String? _open;
  bool _isHeld = false;
  bool _isDisposed = false;
  Timer? _closing;

  @override
  Stream<SoundDeviceEvent> get events => _events.stream;

  @override
  bool get isOutputOpen => _open != null;

  /// What [outputDelay] says while an output is open.
  Duration delay = Duration.zero;

  @override
  Duration get outputDelay => isOutputOpen ? delay : Duration.zero;

  /// Unplugs the open device of [kind].
  void lose(SoundDeviceKind kind) {
    if (_isDisposed) return;
    switch (kind) {
      case SoundDeviceKind.output:
        if (_open case final id?) {
          outputs = [...outputs.where((device) => device.id != id)];
          _open = null;
          if (_isHeld || _sources.isNotEmpty) _openOutput();
          _events.add(SoundDeviceEvent.outputLost);
        }
      case SoundDeviceKind.input:
        if (_recording case final recording?) {
          inputs = [...inputs.where((device) => device.id != recording.id)];
          recording._end();
          _events.add(SoundDeviceEvent.inputLost);
        }
    }
  }

  /// The system's default output became another, which the output follows.
  void moveOutput() => _events.add(SoundDeviceEvent.outputMoved);

  /// Records [samples].
  void feed(Float32List samples) => _recording?._blocks.add(samples);

  String? _choose(List<SoundDevice> devices, String? id) {
    if (refusals > 0) {
      refusals--;
      return null;
    }
    if (devices.any((device) => device.id == id)) return id;
    for (final device in devices) {
      if (device.isDefault) return device.id;
    }
    return devices.firstOrNull?.id;
  }

  bool _openOutput() {
    _open = _choose(outputs, _outputId);
    if (_open case final id?) {
      openedOutputs.add(id);
    } else {
      for (final source in [..._sources]) {
        source._over(wasHeard: false);
      }
    }
    _settle();
    return isOutputOpen;
  }

  void _settle() {
    _closing?.cancel();
    _closing = null;
    if (_isDisposed || _isHeld || _sources.isNotEmpty || !isOutputOpen) return;
    _closing = Timer(closesAfter + outputDelay, () => _open = null);
  }

  @override
  Future<List<SoundDevice>> devices(SoundDeviceKind kind) async =>
      _isDisposed ? [] : [...kind == SoundDeviceKind.output ? outputs : inputs];

  @override
  Future<bool> holdOutput(String? id) async {
    if (_isDisposed) return false;
    _isHeld = true;
    final isSame = id == _outputId;
    _outputId = id;
    if (!isSame || !isOutputOpen) return _openOutput();
    _settle();
    return true;
  }

  @override
  void releaseOutput() {
    _isHeld = false;
    _settle();
  }

  @override
  void chooseInput(String? id) => _inputId = id;

  @override
  Future<SoundSamples?> decode(
    Uint8List file, {
    Duration longest = const Duration(minutes: 10),
  }) async {
    if (_isDisposed || file.length <= _headSize || file.first != 0x52) {
      return null;
    }
    final data = ByteData.sublistView(file);
    final values = Float32List.fromList([
      for (var at = _headSize; at + 1 < file.length; at += 2)
        data.getInt16(at, Endian.little) / 32768,
    ]);
    final samples = SoundSamples(
      values,
      channels: data.getUint16(22, Endian.little),
    );
    final length = SampleTime.durationOf(samples.frames);
    return length > longest ? null : samples;
  }

  static const int _headSize = 44;

  @override
  SoundSource play(Float32List samples, {int channels = 1, double gain = 1}) {
    played.add(gain);
    final source = _add(gain);
    source._timer = Timer(
      SampleTime.durationOf(samples.length ~/ channels),
      () => source._over(wasHeard: true),
    );
    if (source._ended.isCompleted) source._timer?.cancel();
    return source;
  }

  @override
  SoundSource attach({required int read, required int user, double gain = 1}) =>
      _add(gain);

  _FakeSource _add(double gain) {
    final source = _FakeSource(this, gain);
    if (_isDisposed) return source.._over(wasHeard: false);
    _sources.add(source);
    if (!isOutputOpen) _openOutput();
    _settle();
    return source;
  }

  @override
  Future<SoundRecording?> record() async {
    if (_isDisposed || _recording != null) return null;
    final id = _choose(inputs, _inputId);
    if (id == null) return null;
    openedInputs.add(id);
    return _recording = _FakeRecording(this, id);
  }

  @override
  Future<void> dispose() async {
    if (_isDisposed) return;
    for (final source in [..._sources]) {
      source._over(wasHeard: true);
    }
    _recording?._end();
    _isDisposed = true;
    _open = null;
    _closing?.cancel();
    await _events.close();
  }
}

final class _FakeSource implements SoundSource {
  _FakeSource(this._layer, this.gain);

  final FakeSoundDeviceLayer _layer;
  final Completer<bool> _ended = Completer();
  double gain;
  Timer? _timer;

  @override
  Future<bool> get ended => _ended.future;

  @override
  void setGain(double gain, {Duration fade = Duration.zero}) =>
      this.gain = gain;

  @override
  void stop() => _over(wasHeard: _layer.isOutputOpen);

  void _over({required bool wasHeard}) {
    if (_ended.isCompleted) return;
    _timer?.cancel();
    _ended.complete(wasHeard);
    if (_layer._sources.remove(this)) _layer._settle();
  }
}

final class _FakeRecording implements SoundRecording {
  _FakeRecording(this._layer, this.id);

  final FakeSoundDeviceLayer _layer;
  final String id;
  final StreamController<Float32List> _blocks = StreamController();

  @override
  Stream<Float32List> get blocks => _blocks.stream;

  void _end() {
    if (identical(_layer._recording, this)) _layer._recording = null;
    if (!_blocks.isClosed) unawaited(_blocks.close());
  }

  @override
  Future<void> stop() async => _end();
}

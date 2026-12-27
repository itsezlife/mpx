import 'dart:async';
import 'dart:convert' show Utf8Decoder;
import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:meta/meta.dart';
import 'package:mpx_core/src/audio/sample_time.dart';
import 'package:mpx_core/src/sound/device/device_symbols.dart';
import 'package:mpx_core/src/sound/device/sound_device_layer.dart';

/// The layer over the native library, or null where the app has none that
/// fits.
SoundDeviceLayer? $openSoundDeviceLayer({
  required bool isSilent,
  required Duration closesAfter,
  required Duration limit,
}) {
  // The compiler knows the answer for its target, so that a phone's app leaves
  // all of this out.
  if (Platform.isAndroid || Platform.isIOS) return null;
  try {
    if (soundLibraryAbiVersion() != soundAbiVersion) return null;
    // The one sign of a target no library was bundled for.
    // ignore: avoid_catching_errors
  } on ArgumentError {
    return null;
  }
  return SoundDeviceLayer$VM.create(
    isSilent: isSilent,
    closesAfter: closesAfter,
    limit: limit,
  );
}

/// The layer of `native/device`: the devices, the mixing and the thread that
/// opens them are there; when a device is open is decided here.
final class SoundDeviceLayer$VM implements SoundDeviceLayer, Finalizable {
  SoundDeviceLayer$VM._(
    this.closesAfter,
    this.limit, {
    required bool opensOutput,
  }) : _opensOutput = opensOutput;

  /// Creates a layer, or answers null when there is no memory for one.
  ///
  /// Without [opensOutput] a source waits for [mix], in a test.
  static SoundDeviceLayer$VM? create({
    required bool isSilent,
    required Duration closesAfter,
    Duration limit = SoundDeviceLayer.defaultLimit,
    @visibleForTesting bool opensOutput = true,
  }) {
    final layer = SoundDeviceLayer$VM._(
      closesAfter,
      limit,
      opensOutput: opensOutput,
    );
    final port = RawReceivePort(layer._onEvent, 'mpx_core sound device layer');
    final handle = soundLayerCreate(
      isSilent ? 1 : 0,
      NativeApi.postCObject,
      port.sendPort.nativePort,
    );
    if (handle == nullptr) {
      port.close();
      return null;
    }
    layer
      .._port = port
      .._handle = handle;
    // A hot restart ends the isolate without a dispose.
    _finalizer.attach(layer, handle.cast(), detach: layer);
    return layer;
  }

  static final NativeFinalizer _finalizer = NativeFinalizer(
    Native.addressOf(soundLayerDestroy),
  );

  static const int _output = 0;
  static const int _input = 1;

  /// Long enough for no click, too short to be heard as a fade.
  static const Duration _stopFade = Duration(milliseconds: 5);

  @override
  final Duration closesAfter;

  /// How long a device may take to open.
  final Duration limit;

  final bool _opensOutput;
  late final RawReceivePort _port;
  late final Pointer<SoundLayerHandle> _handle;
  final StreamController<SoundDeviceEvent> _events =
      StreamController.broadcast();
  final Map<int, Completer<int>> _requests = {};
  bool _isDisposed = false;

  // --- The output ---

  final Map<int, _Source> _sources = {};
  String? _outputId;
  bool _isHeld = false;
  bool _isOpen = false;
  Future<bool>? _opening;

  /// The last opening that was lost. The loss may be told before the opening
  /// itself is.
  int _lostOutput = 0;
  Timer? _closing;

  // --- The input ---

  String? _inputId;
  _Recording? _recording;

  @override
  Stream<SoundDeviceEvent> get events => _events.stream;

  @override
  bool get isOutputOpen => _isOpen;

  @override
  Duration get outputDelay =>
      _isOpen ? SampleTime.durationOf(soundOutputHeld(_handle)) : Duration.zero;

  /// Answers with what the native side does: 0 for a failure.
  Future<int> _ask(int request) {
    if (request == 0) return Future.value(0);
    final answer = _requests[request] = Completer();
    return answer.future;
  }

  Future<int> _open(int kind, String? id) => using((arena) {
    final text = id == null
        ? nullptr
        : id.toNativeUtf8(allocator: arena).cast<Char>();
    final request = _lastOpening[kind] = soundDeviceOpen(_handle, kind, text);
    final answer = _ask(request);
    return answer.timeout(
      limit,
      onTimeout: () {
        // It may open after all, for nobody by then. Another opening closes it
        // by itself, and is not to be closed for it.
        answer.then((number) {
          if (number == 0 || _isDisposed) return;
          if (_lastOpening[kind] != request) return;
          unawaited(_ask(soundDeviceClose(_handle, kind)));
        }).ignore();
        return 0;
      },
    );
  });

  /// The last request to open a device of each kind.
  final List<int> _lastOpening = [0, 0];

  @override
  Future<List<SoundDevice>> devices(SoundDeviceKind kind) async {
    if (_isDisposed || await _ask(soundDevicesList(_handle)) == 0) return [];
    if (_isDisposed) return [];
    return using((arena) {
      final id = arena<Char>(soundIdSize);
      final name = arena<Char>(soundNameSize);
      final found = <SoundDevice>[];
      while (true) {
        final isDefault = soundDeviceAt(
          _handle,
          kind == SoundDeviceKind.output ? _output : _input,
          found.length,
          id,
          name,
        );
        if (isDefault < 0) return found;
        found.add(
          SoundDevice(
            id: id.cast<Utf8>().toDartString(),
            // A long name is cut by bytes, which may split a character.
            name: _decode(name),
            isDefault: isDefault > 0,
          ),
        );
      }
    });
  }

  static String _decode(Pointer<Char> text) {
    final units = text.cast<Utf8>();
    return const Utf8Decoder(
      allowMalformed: true,
    ).convert(units.cast<Uint8>().asTypedList(units.length));
  }

  @override
  Future<bool> holdOutput(String? id) {
    if (_isDisposed) return Future.value(false);
    _isHeld = true;
    final isSame = id == _outputId;
    _outputId = id;
    if (isSame && _opening != null) return _opening!;
    if (isSame && _isOpen) {
      _settle();
      return Future.value(true);
    }
    return _openOutput();
  }

  @override
  void releaseOutput() {
    _isHeld = false;
    _settle();
  }

  Future<bool> _openOutput() {
    late final Future<bool> opening;
    Future<bool> run() async {
      final number = await _open(_output, _outputId);
      // Another device was asked for since; that one counts.
      if (!identical(_opening, opening)) return _opening ?? _isOpen;
      _opening = null;
      if (_isDisposed) return false;
      _isOpen = number != 0;
      if (!_isOpen) {
        for (final source in [..._sources.values]) {
          source._remove(wasHeard: false);
        }
      } else if (number == _lostOutput) {
        _onOutputLost();
        return _opening ?? false;
      }
      _settle();
      return _isOpen;
    }

    return _opening = opening = run();
  }

  /// Closes the output once nobody needs it, and no sooner than
  /// [closesAfter] after the last sound was heard.
  void _settle() {
    _closing?.cancel();
    _closing = null;
    if (_isDisposed || _isHeld || _sources.isNotEmpty || !_isOpen) return;
    _closing = Timer(closesAfter + outputDelay, () {
      _closing = null;
      _isOpen = false;
      unawaited(_ask(soundDeviceClose(_handle, _output)));
    });
  }

  void _onOutputLost() {
    _isOpen = false;
    for (final source in [..._sources.values]) {
      if (source._isStopping) source._remove(wasHeard: true);
    }
    // Once: when no output is left, the next one who needs it tries again.
    if (_isHeld || _sources.isNotEmpty) unawaited(_openOutput());
    _events.add(SoundDeviceEvent.outputLost);
  }

  @override
  Future<SoundSamples?> decode(
    Uint8List file, {
    Duration longest = const Duration(minutes: 10),
  }) async {
    if (_isDisposed) return null;
    return _readApart(file, SampleTime.samplesIn(longest));
  }

  // Static, so that what goes to the isolate holds no layer.
  static Future<SoundSamples?> _readApart(Uint8List file, int longest) =>
      Isolate.run(() => _read(file, longest));

  static SoundSamples? _read(Uint8List file, int longest) => using((arena) {
    final bytes = arena<Uint8>(file.isEmpty ? 1 : file.length);
    bytes.asTypedList(file.length).setAll(0, file);
    final samples = arena<Pointer<Float>>();
    final channels = arena<Int32>();
    final frames = soundFileRead(
      bytes,
      file.length,
      longest,
      samples,
      channels,
    );
    if (frames < 0) return null;
    final values = Float32List.fromList(
      samples.value.asTypedList(frames * channels.value),
    );
    soundSamplesFree(samples.value);
    return SoundSamples(values, channels: channels.value);
  });

  @override
  SoundSource play(Float32List samples, {int channels = 1, double gain = 1}) {
    assert(channels == 1 || channels == 2, 'one or two channels');
    if (_isDisposed) return const _Unheard();
    final data = malloc<Float>(samples.isEmpty ? 1 : samples.length);
    data.asTypedList(samples.length).setAll(0, samples);
    final id = soundSourcePlay(
      _handle,
      data,
      samples.length ~/ channels,
      channels,
      gain,
    );
    malloc.free(data);
    return _add(id);
  }

  @override
  SoundSource attach({required int read, required int user, double gain = 1}) =>
      _isDisposed
      ? const _Unheard()
      : _add(
          soundSourceAttach(
            _handle,
            Pointer.fromAddress(read),
            Pointer.fromAddress(user),
            gain,
          ),
        );

  SoundSource _add(int id) {
    if (id == 0) return const _Unheard();
    final source = _sources[id] = _Source(this, id);
    _settle();
    if (_opensOutput && !_isOpen && _opening == null) unawaited(_openOutput());
    return source;
  }

  @override
  void chooseInput(String? id) => _inputId = id;

  @override
  Future<SoundRecording?> record() async {
    if (_isDisposed || _recording != null) return null;
    final recording = _recording = _Recording(this);
    final number = await _open(_input, _inputId);
    if (number == 0 || recording._isOver) {
      // Stopped meanwhile by a dispose or by the loss of the device.
      recording._end();
      return null;
    }
    recording
      .._number = number
      .._drain();
    if (number == recording._lost) {
      recording._end();
      return null;
    }
    return recording;
  }

  /// Keeps the devices from doing anything for [time], as one that hangs.
  @visibleForTesting
  void stall(Duration time) => soundLayerStall(_handle, time.inMilliseconds);

  /// Makes a device stop as if it were unplugged; false where none is open.
  @visibleForTesting
  Future<bool> lose(SoundDeviceKind kind) async {
    if (_isDisposed) return false;
    final request = soundDeviceLose(
      _handle,
      kind == SoundDeviceKind.output ? _output : _input,
    );
    return await _ask(request) != 0;
  }

  /// Mixes [frames] stereo frames, as an open output does.
  @visibleForTesting
  Float32List mix(int frames) => using((arena) {
    final out = arena<Float>(frames * 2);
    soundLayerMix(_handle, out, frames);
    return Float32List.fromList(out.asTypedList(frames * 2));
  });

  void _onEvent(List<Object?> event) {
    if (_isDisposed) return;
    final [type, a, b] = event.cast<int>();
    switch (type) {
      case SoundLayerEvent.answer:
        _requests.remove(a)?.complete(b);
      case SoundLayerEvent.outputLost:
        _lostOutput = a;
        // While another opening is under way its answer says what stands.
        if (_isOpen && _opening == null) _onOutputLost();
      case SoundLayerEvent.outputMoved:
        _events.add(SoundDeviceEvent.outputMoved);
      case SoundLayerEvent.inputLost:
        _recording?._onLost(a);
      case SoundLayerEvent.sourceEnded:
        _sources[a]?._over(wasHeard: true);
      case SoundLayerEvent.inputReady:
        _recording?._drain();
    }
  }

  static Future<void> _destroy(int address) =>
      Isolate.run(() => soundLayerDestroy(Pointer.fromAddress(address)));

  @override
  Future<void> dispose() async {
    if (_isDisposed) return;
    for (final source in [..._sources.values]) {
      source._remove(wasHeard: _isOpen);
    }
    _recording?._end();
    _isDisposed = true;
    _isOpen = false;
    // The last source that ended above has set it anew.
    _closing?.cancel();
    for (final answer in _requests.values) {
      answer.complete(0);
    }
    _requests.clear();
    _finalizer.detach(this);
    // It waits for the devices to close: not on this isolate.
    await _destroy(_handle.address);
    _port.close();
    await _events.close();
  }
}

final class _Source implements SoundSource {
  _Source(this._layer, this._id);

  final SoundDeviceLayer$VM _layer;
  final int _id;
  final Completer<bool> _ended = Completer();
  bool _isStopping = false;

  @override
  Future<bool> get ended => _ended.future;

  @override
  void setGain(double gain, {Duration fade = Duration.zero}) {
    if (_ended.isCompleted || _isStopping) return;
    soundSourceGain(_layer._handle, _id, gain, SampleTime.samplesIn(fade), 0);
  }

  @override
  void stop() {
    if (_ended.isCompleted || _isStopping) return;
    if (!_layer._isOpen) return _remove(wasHeard: false);
    _isStopping = true;
    soundSourceGain(
      _layer._handle,
      _id,
      0,
      SampleTime.samplesIn(SoundDeviceLayer$VM._stopFade),
      1,
    );
  }

  void _remove({required bool wasHeard}) {
    soundSourceRemove(_layer._handle, _id);
    _over(wasHeard: wasHeard);
  }

  void _over({required bool wasHeard}) {
    if (_ended.isCompleted) return;
    _layer._sources.remove(_id);
    _ended.complete(wasHeard);
    _layer._settle();
  }
}

final class _Unheard implements SoundSource {
  const _Unheard();

  @override
  Future<bool> get ended => Future.value(false);

  @override
  void setGain(double gain, {Duration fade = Duration.zero}) {}

  @override
  void stop() {}
}

final class _Recording implements SoundRecording {
  _Recording(this._layer);

  final SoundDeviceLayer$VM _layer;
  final StreamController<Float32List> _blocks = StreamController();

  /// The number of the opening, 0 until it is told.
  int _number = 0;
  int _lost = 0;
  bool _isOver = false;

  static const int _blockSize = SoundDeviceLayer.sampleRate ~/ 10;

  @override
  Stream<Float32List> get blocks => _blocks.stream;

  void _drain() {
    // Before the answer the layer's thread may still be emptying the store.
    if (_isOver || _number == 0) return;
    using((arena) {
      final out = arena<Float>(_blockSize);
      while (true) {
        final count = soundInputRead(_layer._handle, out, _blockSize);
        if (count == 0) return;
        _blocks.add(Float32List.fromList(out.asTypedList(count)));
      }
    });
  }

  void _onLost(int number) {
    _lost = number;
    if (number != _number) return;
    _drain();
    _end();
    _layer._events.add(SoundDeviceEvent.inputLost);
  }

  void _end() {
    if (_isOver) return;
    _isOver = true;
    unawaited(
      _layer._ask(soundDeviceClose(_layer._handle, SoundDeviceLayer$VM._input)),
    );
    if (identical(_layer._recording, this)) _layer._recording = null;
    unawaited(_blocks.close());
  }

  @override
  Future<void> stop() async {
    if (_isOver) return;
    _drain();
    _end();
  }
}

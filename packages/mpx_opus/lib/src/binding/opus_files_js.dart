import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_opus/src/binding/opus_failure.dart';
import 'package:mpx_opus/src/binding/opus_files.dart';
import 'package:mpx_opus/src/binding/opus_worker_js.dart';
import 'package:mpx_opus/src/libopus_web_files.dart';

/// The WASM library in a worker, or null in a browser that has neither.
OpusFiles? $opusFiles(LibopusWebFiles web) =>
    OpusWorker.isSupported ? OpusFiles$JS(web) : null;

/// Files written and read by the WASM library. The worker does all of it and
/// answers in the order it was asked.
final class OpusFiles$JS implements OpusFiles {
  /// Creates it, with the library from [_web].
  const OpusFiles$JS(this._web);

  final LibopusWebFiles _web;

  OpusWorker get _worker => OpusWorker.of(_web);

  @override
  Future<OggOpusEncoder> startEncoder(OggOpusSettings settings) async {
    final worker = _worker;
    final answer = await worker.ask('startEncoder', {
      'bitrate': settings.bitrate,
      'forVoice': settings.tuning == OggOpusTuning.voice,
      'pageSamples':
          settings.pageDuration.inMicroseconds *
          OggOpusCodec.sampleRate ~/
          Duration.microsecondsPerSecond,
      'serial': OpusSerial.next(),
    });
    return _Encoder(worker, answer._int('handle'));
  }

  @override
  Future<OggOpusDecoder> openDecoder(Uint8List file) => _open(file);

  @override
  NativeSoundFile openNative(Uint8List file) =>
      throw const OggOpusFailed(OggOpusFailed.unsupported);

  @override
  NativeSoundFile? openStreamed(NativeSoundBytes bytes) =>
      throw const OggOpusFailed(OggOpusFailed.unsupported);

  Future<_Decoder> _open(Uint8List file) async {
    final worker = _worker;
    final answer = await worker.ask('openDecoder', {'file': file});
    return _Decoder(
      worker,
      answer._int('handle'),
      channels: answer._int('channels'),
      length: answer._int('length'),
    );
  }

  @override
  Future<AudioWaveform> waveformOf(
    Uint8List file, {
    required int length,
  }) async {
    final decoder = await _open(file);
    try {
      // A second at a time: the page draws in between.
      final builder = AudioWaveformBuilder(length: length);
      while (true) {
        final samples = await decoder.read(OggOpusCodec.sampleRate);
        if (samples.isEmpty) return builder.waveform;
        builder.add(samples);
      }
    } finally {
      await decoder.close();
    }
  }

  @override
  Future<Uint8List> crop(
    Uint8List file, {
    required int start,
    required int end,
  }) async {
    final answer = await _worker.ask('crop', {
      'file': file,
      'start': start,
      'end': end,
      'serial': OpusSerial.next(),
    });
    return answer._bytes;
  }

  @override
  Future<Uint8List> join(List<Uint8List> files) async {
    final answer = await _worker.ask('join', {
      'files': files,
      'serial': OpusSerial.next(),
    });
    return answer._bytes;
  }
}

extension on JSObject {
  int _int(String key) => (this[key]! as JSNumber).toDartInt;

  Uint8List get _bytes => (this['bytes']! as JSUint8Array).toDart;
}

/// Something open in the worker. One that is dropped without a close is closed
/// when the page's memory is cleaned up.
abstract base class _Held {
  _Held(this._worker, this._handle, this._closing) {
    _dropped.attach(this, (_worker, _handle, _closing), detach: this);
  }

  static final Finalizer<(OpusWorker, int, String)> _dropped = Finalizer(
    (held) => held.$1.tell(held.$3, {'handle': held.$2}),
  );

  final OpusWorker _worker;
  final int _handle;
  final String _closing;
  bool _isClosed = false;

  Future<JSObject> _ask(
    String call, [
    Map<String, Object> arguments = const {},
  ]) {
    if (_isClosed) throw StateError('It is closed.');
    return _worker.ask(call, {'handle': _handle, ...arguments});
  }

  /// Takes no more calls; the worker has let go of it, or will.
  void _letGo() {
    _isClosed = true;
    _dropped.detach(this);
  }

  Future<void> close() async {
    if (_isClosed) return;
    final closed = _ask(_closing);
    _letGo();
    // One that ended has nothing open.
    await closed.then<void>((_) {}, onError: (_) {});
  }
}

final class _Encoder extends _Held implements OggOpusEncoder {
  _Encoder(OpusWorker worker, int handle)
    : super(worker, handle, 'closeEncoder');

  @override
  Future<Uint8List> add(Float32List samples) async =>
      (await _ask('add', {'samples': samples}))._bytes;

  @override
  Future<Uint8List> flush() async => (await _ask('flush'))._bytes;

  @override
  Future<Uint8List> finish() async {
    final rest = _ask('finish');
    _letGo();
    return (await rest)._bytes;
  }
}

final class _Decoder extends _Held implements OggOpusDecoder {
  _Decoder(
    OpusWorker worker,
    int handle, {
    required this.channels,
    required this.length,
  }) : super(worker, handle, 'closeDecoder');

  @override
  final int channels;

  @override
  final int length;

  @override
  int get position => _position;
  int _position = 0;

  @override
  Future<Float32List> read(int count) async {
    RangeError.checkNotNegative(count, 'count');
    final take = math.min(count, length - _position);
    final block = _ask('read', {'count': take});
    _position += take;
    return ((await block)['samples']! as JSFloat32Array).toDart;
  }

  @override
  Future<void> seek(int position) async {
    final to = position.clamp(0, length);
    final sought = _ask('seek', {'position': to});
    _position = to;
    await sought;
  }
}

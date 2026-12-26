import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_opus/src/binding/opus_files.dart';
import 'package:mpx_opus/src/binding/opus_symbols.dart';

/// The native library, or null where the app has none that fits.
OpusFiles? $opusFiles() {
  try {
    return opusLibraryAbiVersion() == opusAbiVersion
        ? const OpusFiles$VM()
        : null;
    // The one sign of a target no library was bundled for.
    // ignore: avoid_catching_errors
  } on ArgumentError {
    return null;
  }
}

/// Files written and read by the native library.
final class OpusFiles$VM implements OpusFiles {
  /// Creates it; the library must be there.
  const OpusFiles$VM();

  @override
  OggOpusEncoder startEncoder(OggOpusSettings settings) => using((arena) {
    final error = arena<Int32>();
    final encoder = opusEncoderCreate(
      settings.bitrate,
      settings.tuning == OggOpusTuning.voice ? 1 : 0,
      settings.pageDuration.inMicroseconds *
          OggOpusCodec.sampleRate ~/
          Duration.microsecondsPerSecond,
      math.Random().nextInt(1 << 32),
      error,
    );
    if (encoder == nullptr) throw _failure(error.value);
    return _Encoder(encoder);
  });

  @override
  OggOpusDecoder openDecoder(Uint8List file) => using((arena) {
    final error = arena<Int32>();
    final bytes = arena<Uint8>(math.max(file.length, 1));
    bytes.asTypedList(file.length).setAll(0, file);
    final decoder = opusDecoderOpen(bytes, file.length, error);
    if (decoder == nullptr) throw _failure(error.value);
    return _Decoder(decoder);
  });
}

OggOpusFailed _failure(int error) => OggOpusFailed(
  error == opusUnreadable ? OggOpusFailed.unreadable : OggOpusFailed.codec,
  cause: error,
);

/// Work on more samples than this leaves the calling isolate: a tenth of a
/// second, more than a capture block or a player's step.
const int _inPlace = OggOpusCodec.sampleRate ~/ 10;

/// Does [work] on [count] samples at the address [samples].
///
/// On its own at the top level, so what goes to the other isolate is numbers
/// and a static function.
FutureOr<int> _run(
  int Function(int handle, int samples, int count) work,
  int handle,
  int samples,
  int count,
) => count <= _inPlace
    ? work(handle, samples, count)
    : Isolate.run(() => work(handle, samples, count));

int _add(int encoder, int samples, int count) => opusEncoderAdd(
  Pointer.fromAddress(encoder),
  Pointer.fromAddress(samples),
  count,
);

int _read(int decoder, int samples, int count) => opusDecoderRead(
  Pointer.fromAddress(decoder),
  Pointer.fromAddress(samples),
  count,
);

/// A native object whose calls are served one after another.
abstract base class _Served implements Finalizable {
  _Served(this._address, this._finalizer) {
    _finalizer.attach(this, _address, detach: this);
  }

  final Pointer<Void> _address;
  final NativeFinalizer _finalizer;

  Future<void> _last = Future.value();
  bool _isClosed = false;

  Future<T> _serve<T>(FutureOr<T> Function() call) {
    if (_isClosed) throw StateError('It is closed.');
    final served = _last.then((_) => call());
    // The caller gets the error; the next call does not depend on it.
    _last = served.then<void>((_) {}, onError: (_) {});
    return served;
  }

  void _destroy(Pointer<Void> address);

  Future<void> close() async {
    if (_isClosed) return;
    final released = _serve(() {
      _finalizer.detach(this);
      _destroy(_address);
    });
    _isClosed = true;
    await released;
  }
}

final class _Encoder extends _Served implements OggOpusEncoder {
  _Encoder(Pointer<OpusEncoderHandle> handle) : super(handle.cast(), _release);

  static final NativeFinalizer _release = NativeFinalizer(
    Native.addressOf(opusEncoderDestroy),
  );

  Pointer<OpusEncoderHandle> get _handle => _address.cast();

  @override
  void _destroy(Pointer<Void> address) => opusEncoderDestroy(address);

  /// The bytes that [error]'s call made.
  Uint8List _taken(int error) {
    if (error != 0) throw _failure(error);
    final length = opusEncoderPending(_handle);
    if (length == 0) return Uint8List(0);
    return using((arena) {
      final bytes = arena<Uint8>(length);
      opusEncoderTake(_handle, bytes);
      return Uint8List.fromList(bytes.asTypedList(length));
    });
  }

  @override
  Future<Uint8List> add(Float32List samples) async {
    // Copied now: the caller may use its block again once this returns.
    final count = samples.length;
    final copy = malloc<Float>(math.max(count, 1));
    copy.asTypedList(count).setAll(0, samples);
    try {
      return await _serve(
        () async =>
            _taken(await _run(_add, _address.address, copy.address, count)),
      );
    } finally {
      malloc.free(copy);
    }
  }

  @override
  Future<Uint8List> flush() async =>
      _serve(() => _taken(opusEncoderFlush(_handle)));

  @override
  Future<Uint8List> finish() async {
    final rest = _serve(() => _taken(opusEncoderFinish(_handle)));
    unawaited(close());
    return rest;
  }
}

final class _Decoder extends _Served implements OggOpusDecoder {
  _Decoder(Pointer<OpusDecoderHandle> handle)
    : channels = opusDecoderChannels(handle),
      length = opusDecoderLength(handle),
      super(handle.cast(), _release);

  static final NativeFinalizer _release = NativeFinalizer(
    Native.addressOf(opusDecoderDestroy),
  );

  @override
  final int channels;

  @override
  final int length;

  @override
  int get position => _position;
  int _position = 0;

  @override
  void _destroy(Pointer<Void> address) => opusDecoderDestroy(address);

  @override
  Future<Float32List> read(int count) async {
    RangeError.checkNotNegative(count, 'count');
    final take = math.min(count, length - _position);
    final block = _serve(() async {
      if (take == 0) return Float32List(0);
      final samples = malloc<Float>(take * channels);
      try {
        final read = await _run(_read, _address.address, samples.address, take);
        if (read < 0) throw _failure(read);
        return Float32List.fromList(samples.asTypedList(read * channels));
      } finally {
        malloc.free(samples);
      }
    });
    _position += take;
    return block;
  }

  @override
  Future<void> seek(int position) async {
    final to = position.clamp(0, length);
    final sought = _serve(() {
      final error = opusDecoderSeek(_address.cast(), to);
      if (error != 0) throw _failure(error);
    });
    _position = to;
    return sought;
  }
}

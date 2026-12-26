import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_opus/src/binding/opus_failure.dart';
import 'package:mpx_opus/src/binding/opus_files.dart';
import 'package:mpx_opus/src/binding/opus_symbols.dart';
import 'package:mpx_opus/src/libopus_web_files.dart';

/// The native library, or null where the app has none that fits.
OpusFiles? $opusFiles(LibopusWebFiles _) {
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
  Future<OggOpusEncoder> startEncoder(OggOpusSettings settings) async =>
      using((arena) {
        final error = arena<Int32>();
        final encoder = opusEncoderCreate(
          settings.bitrate,
          settings.tuning == OggOpusTuning.voice ? 1 : 0,
          settings.pageDuration.inMicroseconds *
              OggOpusCodec.sampleRate ~/
              Duration.microsecondsPerSecond,
          OpusSerial.next(),
          error,
        );
        if (encoder == nullptr) throw OpusFailure.of(error.value);
        return _Encoder(encoder);
      });

  @override
  Future<OggOpusDecoder> openDecoder(Uint8List file) async =>
      _Decoder(_open(file));

  @override
  NativeSoundFile openNative(Uint8List file) => _described(_open(file));

  @override
  NativeSoundFile? openStreamed(NativeSoundBytes bytes) => using((arena) {
    final struct = arena<OpusBytesStruct>();
    struct.ref
      ..user = Pointer.fromAddress(bytes.user)
      ..read = Pointer.fromAddress(bytes.read)
      ..close = Pointer.fromAddress(bytes.close)
      ..length = bytes.length;
    final error = arena<Int32>();
    final decoder = opusDecoderOpenBytes(struct, error);
    if (decoder != nullptr) return _described(decoder);
    if (error.value == OpusFailure.waits) return null;
    throw OpusFailure.of(error.value);
  });

  static NativeSoundFile _described(
    Pointer<OpusDecoderHandle> decoder,
  ) => NativeSoundFile(
    user: decoder.address,
    read:
        Native.addressOf<
              NativeFunction<
                Int64 Function(
                  Pointer<OpusDecoderHandle>,
                  Pointer<Float>,
                  Int64,
                )
              >
            >(opusDecoderRead)
            .address,
    seek:
        Native.addressOf<
              NativeFunction<Int32 Function(Pointer<OpusDecoderHandle>, Int64)>
            >(opusDecoderSeek)
            .address,
    close: Native.addressOf<NativeFunction<Void Function(Pointer<Void>)>>(
      opusDecoderDestroy,
    ).address,
    channels: opusDecoderChannels(decoder),
    length: opusDecoderLength(decoder),
  );

  // The three below go through a whole file, so they do it on an isolate of
  // their own.

  @override
  Future<AudioWaveform> waveformOf(Uint8List file, {required int length}) =>
      Isolate.run(() => _waveformOf(file, length));

  @override
  Future<Uint8List> crop(
    Uint8List file, {
    required int start,
    required int end,
  }) => Isolate.run(
    () => _edit(
      (editor, arena) => opusEditorAppendRange(
        editor,
        _copy(file, arena),
        file.length,
        start,
        end,
      ),
    ),
  );

  @override
  Future<Uint8List> join(List<Uint8List> files) => Isolate.run(
    () => _edit((editor, arena) {
      for (final file in files) {
        final error = opusEditorAppend(editor, _copy(file, arena), file.length);
        if (error != 0) return error;
      }
      return 0;
    }),
  );
}

Pointer<Uint8> _copy(Uint8List file, Arena arena) {
  final bytes = arena<Uint8>(math.max(file.length, 1));
  bytes.asTypedList(file.length).setAll(0, file);
  return bytes;
}

Pointer<OpusDecoderHandle> _open(Uint8List file) => using((arena) {
  final error = arena<Int32>();
  final decoder = opusDecoderOpen(_copy(file, arena), file.length, error);
  if (decoder == nullptr) throw OpusFailure.of(error.value);
  return decoder;
});

AudioWaveform _waveformOf(Uint8List file, int length) {
  final decoder = _open(file);
  try {
    return using((arena) {
      const step = OggOpusCodec.sampleRate;
      final channels = opusDecoderChannels(decoder);
      final samples = arena<Float>(step * channels);
      final builder = AudioWaveformBuilder(length: length);
      while (true) {
        final read = opusDecoderRead(decoder, samples, step);
        if (read < 0) throw OpusFailure.of(read);
        if (read == 0) return builder.waveform;
        builder.add(samples.asTypedList(read * channels));
      }
    });
  } finally {
    opusDecoderDestroy(decoder.cast());
  }
}

/// The file made of what [add] puts into an editor; [add] gives an error's
/// number or 0.
Uint8List _edit(
  int Function(Pointer<OpusEditorHandle> editor, Arena arena) add,
) {
  final editor = opusEditorCreate();
  if (editor == nullptr) throw OpusFailure.of(OpusFailure.memory);
  try {
    return using((arena) {
      var error = add(editor, arena);
      if (error == 0) error = opusEditorFinish(editor, OpusSerial.next());
      if (error != 0) throw OpusFailure.of(error);
      final length = opusEditorPending(editor);
      final bytes = arena<Uint8>(length);
      opusEditorTake(editor, bytes);
      return Uint8List.fromList(bytes.asTypedList(length));
    });
  } finally {
    opusEditorDestroy(editor);
  }
}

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
    if (error != 0) throw OpusFailure.of(error);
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
        if (read < 0) throw OpusFailure.of(read);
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
      if (error != 0) throw OpusFailure.of(error);
    });
    _position = to;
    return sought;
  }
}
